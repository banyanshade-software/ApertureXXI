import CryptoKit
import Foundation
import GRDB
import Testing
@testable import ApertureReader
import Companion

/// Uses a made-up library with the tables and columns observed in Aperture 3.6.
final class ApertureReaderTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("axxi-ap-\(UUID().uuidString)")
    var library: URL { root.appendingPathComponent("Fake.aplibrary") }

    init() throws { try build(version: 110) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func write(_ path: String, _ text: String = "data") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func build(version: Int) throws {
        try? FileManager.default.removeItem(at: root)
        let apdb = library.appendingPathComponent("Database/apdb")
        try FileManager.default.createDirectory(at: apdb, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["DatabaseVersion": version], format: .xml, options: 0)
            .write(to: library.appendingPathComponent("Database/DataModelVersion.plist"))
        try write("Fake.aplibrary/Masters/2026/a.PEF")
        try write("Fake.aplibrary/Previews/p1.jpg"); try write("Fake.aplibrary/Previews/p2.jpg")
        try write("Fake.aplibrary/Thumbnails/t2.jpg")

        try DatabaseQueue(path: apdb.appendingPathComponent("Library.apdb").path).write { try $0.execute(sql: """
            CREATE TABLE RKFolder (modelId, uuid, folderType, name, parentFolderUuid, folderPath, isMagic, isInTrash);
            INSERT INTO RKFolder VALUES (1,'root',1,NULL,NULL,'1/',1,0),(2,'f',1,'2026','root','1/2/',0,0),
              (3,'p',2,'Voyage','f','1/2/3/',0,0);
            CREATE TABLE RKVolume (modelId, uuid, name);
            INSERT INTO RKVolume VALUES (1,'vol','NoSuchVolume');
            CREATE TABLE RKMaster (modelId, uuid, projectUuid, fileVolumeUuid, fileName, type, subtype,
              fileIsReference, imagePath, fileSize, imageDate, isInTrash);
            INSERT INTO RKMaster VALUES (1,'m1','p',NULL,'a.PEF','IMGT','RAWST',0,'2026/a.PEF',4,801260493,0),
              (2,'m2','p','vol','b.PEF','IMGT','RAWST',1,'photos/2018/b.PEF',4,546957941,0);
            CREATE TABLE RKVersion (modelId, uuid, name, versionNumber, masterUuid, imageTimeZoneName, imageDate,
              mainRating, isFlagged, colorLabelIndex, hasEnabledAdjustments, isInTrash);
            INSERT INTO RKVersion VALUES
              (10,'v0','a',0,'m1','Europe/Paris',801260493,0,0,-1,0,0),
              (11,'v1','a',1,'m1','Europe/Paris',801260493,2,1,4,1,0),
              (12,'v2','a - Version 2',2,'m1','Europe/Paris',801260493,-1,0,-1,1,0),
              (13,'w1','b',1,'m2','Europe/Paris',546957941,0,0,-1,0,0);
            CREATE TABLE RKKeyword (modelId, name); INSERT INTO RKKeyword VALUES (1,'church'),(2,'Été');
            CREATE TABLE RKKeywordForVersion (modelId, versionId, keywordId);
            INSERT INTO RKKeywordForVersion VALUES (1,11,1),(2,11,2);
            CREATE TABLE RKImageAdjustment (modelId, name, versionUuid, adjIndex, isEnabled);
            INSERT INTO RKImageAdjustment VALUES (1,'RKRawDecodeOperation','v1',0,1),
              (2,'RKLevelsOperation','v1',2,1),(3,'RKExposureOperation','v1',1,1),(4,'RKCropOperation','v1',3,0);
            CREATE TABLE RKAlbum (modelId, uuid, albumType, albumSubclass, name, folderUuid, isMagic, isInTrash, queryData);
            INSERT INTO RKAlbum VALUES (1,'i',1,1,NULL,'p',0,0,NULL),(2,'al',1,3,'Choix','p',0,0,NULL),
              (3,'sm',1,2,'5 étoiles','p',0,0,x'00'),(4,'mg',1,2,'rejectedAlbum','root',1,0,x'00');
            CREATE TABLE RKAlbumVersion (modelId, versionId, albumId); INSERT INTO RKAlbumVersion VALUES (1,13,2),(2,11,2);
            CREATE TABLE RKStackContent (modelId, stackUuid, versionUuid, orderNumber);
            INSERT INTO RKStackContent VALUES (1,'s','v1',256),(2,'s','v2',128);
            """) }
        try DatabaseQueue(path: apdb.appendingPathComponent("Properties.apdb").path).write { try $0.execute(sql: """
            CREATE TABLE RKIptcProperty (modelId, versionId, propertyKey, stringId);
            CREATE TABLE RKExifStringProperty (modelId, versionId, propertyKey, stringId);
            CREATE TABLE RKUniqueString (modelId, stringProperty);
            INSERT INTO RKUniqueString VALUES (1,'Une légende'),(2,'PENTAX K-5   '),(3,'DA 70mm');
            INSERT INTO RKExifStringProperty VALUES (1,11,'Model',2),(2,11,'LensModel',3); INSERT INTO RKIptcProperty VALUES (1,11,'Caption',1);
            """) }
        try DatabaseQueue(path: apdb.appendingPathComponent("ImageProxies.apdb").path).write { try $0.execute(sql: """
            CREATE TABLE RKImageProxyState (versionUuid, fullSizePreviewUpToDate, fullSizePreviewPath, thumbnailPath);
            INSERT INTO RKImageProxyState VALUES ('v1',1,'p1.jpg','missing.jpg'),('v2',0,'p2.jpg','t2.jpg');
            """) }
    }

    private func digests() throws -> [String: String] {
        var result: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: library.path) {
            let data = try? Data(contentsOf: library.appendingPathComponent(path))
            result[path] = data.map { SHA256.hash(data: $0).description } ?? "folder"
        }
        return result
    }

    @Test func readsStructureAndMetadata() throws {
        let read = try ApertureLibrary(contentsOf: library)
        #expect(read.folders.map(\.name) == ["2026", "Voyage"])
        #expect(read.folders.map(\.isProject) == [false, true])
        #expect(read.versions.map(\.uuid) == ["w1", "v1", "v2"]) // by date, version 0 hidden
        let version = try #require(read.versions.first { $0.uuid == "v1" })
        #expect(version.captureDate == "2026-05-23 22:21:33")
        #expect(version.rating == 2 && version.isFlagged && version.colorLabel == 4)
        #expect(version.keywords == ["church", "Été"])
        #expect(version.camera == "PENTAX K-5" && version.lens == "DA 70mm")
        #expect(version.iptc == ["Caption": "Une légende"])
        #expect(version.adjustments == ["RKExposureOperation", "RKLevelsOperation"])
        #expect(read.albums.map(\.name).sorted() == ["5 étoiles", "Choix"])
        #expect(read.albums.first { $0.name == "Choix" }?.versionUuids == ["w1", "v1"])
        #expect(read.albums.first { $0.isSmart }?.query != nil)
        #expect(read.stacks.map(\.versionUuids) == [["v2", "v1"]])
    }

    @Test func outdatedPreviewFallsBackToThumbnail() throws {
        let read = try ApertureLibrary(contentsOf: library)
        #expect(read.versions.first { $0.uuid == "v1" }?.renderedImage?.lastPathComponent == "p1.jpg")
        #expect(read.versions.first { $0.uuid == "v2" }?.renderedImage?.lastPathComponent == "t2.jpg")
    }

    @Test func locatesOriginals() throws {
        let read = try ApertureLibrary(contentsOf: library)
        let managed = try #require(read.masters.first { !$0.isReferenced })
        let referenced = try #require(read.masters.first { $0.isReferenced })
        #expect(read.locate(managed) != nil)
        #expect(read.locate(referenced) == nil)
        try write("Moved/2018/b.PEF", "wrong size")
        #expect(read.locate(referenced, searching: [root.appendingPathComponent("Moved")]) == nil)
        try write("Moved/2018/b.PEF")
        #expect(read.locate(referenced, searching: [root.appendingPathComponent("Moved")]) != nil)
    }

    @Test func neverChangesTheLibrary() throws {
        let before = try digests()
        let read = try ApertureLibrary(contentsOf: library)
        _ = read.masters.map { read.locate($0) }
        #expect(try digests() == before)
    }

    @Test func companionLeavesApertureDataAlone() throws {
        let before = try digests()
        #expect(try CompanionStore(library: library).overrides().isEmpty)
        try CompanionStore(library: library).save(["v1": VersionOverrides()])
        #expect(try digests() == before) // looking, or changing nothing, creates nothing

        let store = CompanionStore(library: library)
        try store.save(["v1": .init(rating: 5, keywords: ["été", "mer"]), "v2": .init(isFlagged: false, colorLabel: 0)])
        let saved = try CompanionStore(library: library).overrides()
        #expect(saved == ["v1": .init(rating: 5, keywords: ["été", "mer"]), "v2": .init(isFlagged: false, colorLabel: 0)])
        try store.save(["v2": .init()])
        #expect(try store.overrides().keys.sorted() == ["v1"])

        #expect(try digests().filter { !$0.key.hasPrefix(CompanionStore.folderName) } == before)
        #expect(try ApertureLibrary(contentsOf: library).versions.count == 3)
    }

    @Test func companionNeedsTheLibrary() throws {
        let store = CompanionStore(library: root.appendingPathComponent("Unplugged.aplibrary"))
        #expect(throws: CompanionError.libraryMissing) { try store.save(["v": .init(rating: 1)]) }
    }

    @Test func refusesOtherFormats() throws {
        #expect(throws: ApertureError.notALibrary) { try ApertureLibrary(contentsOf: self.root) }
        try build(version: 90)
        #expect(throws: ApertureError.unsupportedVersion(90)) { try ApertureLibrary(contentsOf: self.library) }
    }
}
