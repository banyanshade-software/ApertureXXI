import CoreGraphics
import Foundation
import GRDB
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Catalog
@testable import Ingest

final class ImportTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("axxi-\(UUID().uuidString)")
    let source: URL
    let library: PhotoLibrary

    init() throws {
        source = root.appendingPathComponent("Card")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        library = try PhotoLibrary.create(at: root.appendingPathComponent("Test.aperturexxi"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// JPEG data whatever the extension: enough to exercise RAW pairing without a real RAW file.
    @discardableResult
    func image(_ name: String, date: String? = "2010:05:01 12:00:00", gray: CGFloat = 0.5) throws -> URL {
        let url = source.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        var properties: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "PENTAX K-5"]]
        var exif: [CFString: Any] = [kCGImagePropertyExifLensModel: "DA 70mm"]
        if let date { exif[kCGImagePropertyExifDateTimeOriginal] = date }
        properties[kCGImagePropertyExifDictionary] = exif
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    func scan() throws -> ScanResult { try ImportScanner(library: library).scan(source) }

    @Test func importsIntoLibraryAndKeepsSource() throws {
        let file = try image("sub/a.jpg")
        let before = try Data(contentsOf: file)
        let project = try library.addProject(named: "Été")
        let result = Importer(library: library).run(try scan().candidates, into: project)
        #expect(result.importedCount == 1 && result.failures.isEmpty)

        let original = try #require(try library.originals(inProject: project.id).first)
        #expect(original.captureDate == "2010-05-01 12:00:00")
        #expect(original.cameraModel == "PENTAX K-5")
        #expect(original.lensModel == "DA 70mm")
        #expect(original.pixelWidth == 40)
        let stored = try #require(try library.files(ofOriginal: original.id).first)
        #expect(stored.path == "Originals/2010/05/01/a.jpg")
        #expect(try Data(contentsOf: library.location(of: stored)) == before)
        #expect(try Data(contentsOf: file) == before)
        #expect(try library.projects().first?.versionCount == 1)
    }

    @Test func pairsRawWithJpeg() throws {
        try image("IMGP1.PEF"); try image("IMGP1.JPG", gray: 0.2)
        try image("IMGP2.PEF"); try image("IMGP2.JPG", date: "2011:01:01 00:00:00", gray: 0.3)
        let candidates = try scan().candidates
        #expect(candidates.count == 3)
        let pair = try #require(candidates.first { $0.jpeg != nil })
        #expect(pair.primary.lastPathComponent == "IMGP1.PEF")

        let project = try library.addProject(named: "P")
        #expect(Importer(library: library).run([pair], into: project).importedCount == 1)
        let original = try #require(try library.originals(inProject: project.id).first)
        #expect(try library.files(ofOriginal: original.id).map(\.role) == [.primary, .jpeg])
    }

    @Test func detectsDuplicatesEvenRenamed() throws {
        let a = try image("a.jpg")
        let project = try library.addProject(named: "P")
        _ = Importer(library: library).run(try scan().candidates, into: project)
        try FileManager.default.moveItem(at: a, to: source.appendingPathComponent("renamed.jpg"))
        try image("new.jpg", gray: 0.9)
        try FileManager.default.copyItem(at: source.appendingPathComponent("new.jpg"),
                                         to: source.appendingPathComponent("new2.jpg"))
        let flags = Dictionary(uniqueKeysWithValues: try scan().candidates.map {
            ($0.primary.lastPathComponent, $0.isDuplicate)
        })
        #expect(flags == ["renamed.jpg": true, "new.jpg": false, "new2.jpg": true])
    }

    @Test func sameNameDoesNotOverwrite() throws {
        try image("x/a.jpg", gray: 0.1); try image("y/a.jpg", gray: 0.9)
        let project = try library.addProject(named: "P")
        #expect(Importer(library: library).run(try scan().candidates, into: project).importedCount == 2)
        let folder = library.url.appendingPathComponent("Originals/2010/05/01")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["a-2.jpg", "a.jpg"])
    }

    @Test func inPlaceCopiesNothing() throws {
        let file = try image("a.jpg")
        let project = try library.addProject(named: "P")
        _ = Importer(library: library).run(try scan().candidates, into: project, storage: .inPlace)
        let original = try #require(try library.originals(inProject: project.id).first)
        let stored = try #require(try library.files(ofOriginal: original.id).first)
        #expect(stored.storage == .referenced)
        #expect(library.location(of: stored).resolvingSymlinksInPath() == file.resolvingSymlinksInPath())
        #expect(try FileManager.default.contentsOfDirectory(
            atPath: library.url.appendingPathComponent("Originals").path).isEmpty)
    }

    @Test func reportsBrokenImagesAndSkipsOtherFiles() throws {
        try image("good.jpg")
        try Data("not an image".utf8).write(to: source.appendingPathComponent("broken.jpg"))
        try Data("video".utf8).write(to: source.appendingPathComponent("clip.mov"))
        try image("Old.aplibrary/Masters/inside.jpg")
        let result = try scan()
        #expect(result.candidates.map(\.primary.lastPathComponent) == ["good.jpg"])
        #expect(result.failures.map(\.url.lastPathComponent) == ["broken.jpg"])
    }

    @Test func failedPairLeavesNothingBehind() throws {
        try image("a.PEF"); let jpeg = try image("a.JPG", gray: 0.2)
        let candidates = try scan().candidates
        try FileManager.default.removeItem(at: jpeg)
        let project = try library.addProject(named: "P")
        let result = Importer(library: library).run(candidates, into: project)
        #expect(result.importedCount == 0 && result.failures.count == 1)
        let folder = library.url.appendingPathComponent("Originals/2010/05/01")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        #expect(try library.originals(inProject: project.id).isEmpty)
    }

    @Test func listsEntriesByDate() throws {
        try image("late.jpg", date: "2012:01:01 00:00:00", gray: 0.1); try image("early.jpg", gray: 0.9)
        let project = try library.addProject(named: "P"), empty = try library.addProject(named: "Q")
        _ = Importer(library: library).run(try scan().candidates, into: project)
        #expect(try library.entries(inProject: project.id).map(\.version.name) == ["early", "late"])
        #expect(try library.entries().count == 2)
        #expect(try library.entries(inProject: empty.id).isEmpty)
    }

    @Test func savesRatingFlagAndKeywords() throws {
        try image("a.jpg")
        let project = try library.addProject(named: "P")
        _ = Importer(library: library).run(try scan().candidates, into: project)
        let id = try #require(try library.entries().first).version.id
        try library.save([(id, -1, true, 4, ["mer", "Été", "mer"])])
        let entry = try #require(try library.entries().first)
        #expect(entry.version.rating == -1 && entry.version.isFlagged && entry.version.colorLabel == 4)
        #expect(Set(entry.keywords) == ["mer", "Été"])
        #expect(throws: (any Error).self) { try self.library.save([(id, 9, false, nil, [])]) }
        #expect(try library.entries().first?.keywords.count == 2) // nothing half saved
    }

    @Test func upgradesOldLibraryAfterBackup() throws {
        let url = root.appendingPathComponent("Old.aperturexxi")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let old = try DatabaseQueue(path: url.appendingPathComponent("catalog.sqlite").path)
        try Schema.migrator.migrate(old, upTo: "v1")
        try old.write { try $0.execute(sql: """
            INSERT INTO project VALUES ('p', 'P', '2026-01-01');
            INSERT INTO original (id, projectId, importedAt) VALUES ('o', 'p', '2026-01-01');
            INSERT INTO originalFile (id, originalId, role, storage, path, size, sha256)
              VALUES ('f', 'o', 'primary', 'managed', 'x', 1, 'h');
            INSERT INTO version VALUES ('v', 'o', 'a', 3);
            """) }
        try old.close()
        let entry = try #require(try PhotoLibrary.open(at: url).entries().first)
        #expect(entry.version.rating == 3 && !entry.version.isFlagged)
        #expect(try FileManager.default.contentsOfDirectory(
            atPath: url.appendingPathComponent("Backups").path).count == 1)
    }

    @Test func undatedImages() throws {
        try image("a.jpg", date: "0000:00:00 00:00:00")
        #expect(try scan().candidates.first?.metadata.captureDate == nil)
    }

    @Test func reopensAndBacksUp() throws {
        _ = try library.addProject(named: "Persist")
        #expect(try PhotoLibrary.open(at: library.url).projects().map(\.project.name) == ["Persist"])
        #expect(FileManager.default.fileExists(atPath: try library.backUp().path))
        #expect(throws: LibraryError.alreadyExists) { try PhotoLibrary.create(at: self.library.url) }
        #expect(throws: LibraryError.notALibrary) { try PhotoLibrary.open(at: self.source) }
    }
}
