// Compares Core Image working formats, 16-bit and 32-bit float per channel: precision, then speed.
// Build with ./build.sh, see README.md.
import CoreImage
import Foundation
import Metal

let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
let formats: [(name: String, format: CIFormat, pixel: MTLPixelFormat)] = [
    ("16f", .RGBAh, .rgba16Float), ("32f", .RGBAf, .rgba32Float),
]

/// The working format is chosen here, per context.
func options(_ format: CIFormat, software: Bool = false) -> [CIContextOption: Any] {
    [.workingFormat: NSNumber(value: format.rawValue), .workingColorSpace: linear,
     .cacheIntermediates: false, .useSoftwareRenderer: software]
}

// MARK: Precision

let side = 128, count = side * side // 16384 levels: a 14-bit RAW
var ramp = [Float](repeating: 1, count: count * 4)
for i in 0..<count {
    let value = Float(i) / Float(count - 1)
    ramp[4 * i] = value
    ramp[4 * i + 1] = value * 8 // above 1
    ramp[4 * i + 2] = -value // negative
}
let rampImage = CIImage(bitmapData: ramp.withUnsafeBytes { Data($0) }, bytesPerRow: side * 16,
                        size: CGSize(width: side, height: side), format: .RGBAf, colorSpace: linear)

/// Multiplies the colors, and forces an intermediate result in the working format.
func scaled(_ image: CIImage, by s: CGFloat) -> CIImage {
    image.applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: s, y: 0, z: 0, w: 0),
        "inputGVector": CIVector(x: 0, y: s, z: 0, w: 0),
        "inputBVector": CIVector(x: 0, y: 0, z: s, w: 0),
    ]).insertingIntermediate(cache: false)
}

func measurePrecision(_ name: String, _ context: CIContext, roundTrips: Int) {
    var image = rampImage
    if roundTrips == 0 { image = scaled(image, by: 1.0001) }
    for _ in 0..<roundTrips { image = scaled(scaled(image, by: 1.1), by: 1 / 1.1) }
    var output = [Float](repeating: 0, count: count * 4)
    context.render(image, toBitmap: &output, rowBytes: side * 16,
                   bounds: CGRect(x: 0, y: 0, width: side, height: side), format: .RGBAf, colorSpace: linear)
    let levels = Set((0..<count).map { output[4 * $0] }).count
    var line = "  \(name), \(max(1, roundTrips * 2)) filtre(s) : \(levels) niveaux sur \(count)"
    if roundTrips > 0 {
        let error = (1..<count).map { abs(Double(output[4 * $0] - ramp[4 * $0])) / Double(ramp[4 * $0]) }.max()!
        line += String(format: ", erreur relative max %.1e", error)
    }
    line += ", extrêmes \(output[4 * (count - 1) + 2]) et \(output[4 * (count - 1) + 1])"
    print(line)
}

// MARK: Speed

let width = 4928, height = 3264 // 16 Mpx, as the Pentax K-5
let frame = CGRect(x: 0, y: 0, width: width, height: height)

func measureSpeed(on device: MTLDevice) {
    func texture(_ format: MTLPixelFormat) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }
    func render(_ image: CIImage, to texture: MTLTexture, _ context: CIContext) throws {
        let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: nil)
        destination.colorSpace = linear
        _ = try context.startTask(toRender: image, to: destination).waitUntilCompleted()
    }
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: frame)
    for (name, format, pixel) in formats {
        do {
            let context = CIContext(mtlDevice: device, options: options(format))
            guard let input = texture(pixel), let output = texture(.rgba16Float) else {
                print("  \(name) : mémoire graphique insuffisante")
                continue
            }
            try render(noise, to: input, context)
            let image = CIImage(mtlTexture: input, options: [.colorSpace: linear])!
                .applyingFilter("CIHighlightShadowAdjust", parameters: [
                    "inputShadowAmount": 0.4, "inputHighlightAmount": 0.6, "inputRadius": 10])
                .applyingFilter("CIVibrance", parameters: ["inputAmount": 0.4])
                .applyingFilter("CIColorControls", parameters: ["inputContrast": 1.1])
                .applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 2.5, "inputIntensity": 0.5])
                .cropped(to: frame)
            var times: [Double] = []
            for _ in 0..<12 {
                let start = DispatchTime.now().uptimeNanoseconds
                try render(image, to: output, context)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            }
            let sorted = times.dropFirst(2).sorted() // the first runs compile the shaders
            print(String(format: "  \(name), 4 filtres sur 16 Mpx : médiane %.0f ms (de %.0f à %.0f)",
                         sorted[sorted.count / 2], sorted.first!, sorted.last!))
        } catch {
            print("  \(name) : échec, \(error.localizedDescription)")
        }
    }
}

// MARK: Report

#if arch(x86_64)
let architecture = "x86_64"
#else
let architecture = "arm64"
#endif
print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(architecture)")

let models = Set(CIRAWFilter.supportedCameraModels.map { $0.lowercased() })
for model in ["Pentax K-5", "Pentax K200D"] {
    print("RAW \(model) : \(models.contains(model.lowercased()) ? "pris en charge" : "absent de la liste")")
}

let devices = MTLCopyAllDevices()
if devices.isEmpty { print("Aucune carte graphique compatible Metal.") }
for device in devices {
    print("\nCarte graphique : \(device.name)")
    for (name, format, _) in formats {
        let context = CIContext(mtlDevice: device, options: options(format))
        if context.workingFormat != format { print("  \(name) : format refusé par Core Image") }
        for trips in [0, 1, 10] { measurePrecision(name, context, roundTrips: trips) }
    }
    measureSpeed(on: device)
}

print("\nProcesseur (sans carte graphique)")
measurePrecision("32f", CIContext(options: options(.RGBAf, software: true)), roundTrips: 10)
