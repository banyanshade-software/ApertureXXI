import Foundation
import ImageIO

public struct ImageMetadata: Sendable, Equatable {
    public var captureDate: String?
    public var cameraMake: String?
    public var cameraModel: String?
    public var lensModel: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?

    /// Nil when macOS cannot read the file as an image.
    public init?(contentsOf url: URL) {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any]
        else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        captureDate = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(Self.normalize)
        cameraMake = (tiff?[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespaces)
        cameraModel = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespaces)
        let aux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any]
        lensModel = (exif?[kCGImagePropertyExifLensModel] as? String ?? aux?[kCGImagePropertyExifAuxLensModel] as? String)?
            .trimmingCharacters(in: .whitespaces)
        pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int
        pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
    }

    /// "2010:05:01 12:00:00" becomes "2010-05-01 12:00:00". Unset camera clocks give nil.
    static func normalize(_ exifDate: String) -> String? {
        let halves = exifDate.split(separator: " ")
        guard halves.count == 2 else { return nil }
        let day = halves[0].split(separator: ":"), time = halves[1].split(separator: ":")
        guard day.map(\.count) == [4, 2, 2], time.count == 3,
              (day + time).allSatisfy({ Int($0) != nil }), day[0] != "0000", day[1] != "00", day[2] != "00"
        else { return nil }
        return day.joined(separator: "-") + " " + time.joined(separator: ":")
    }
}
