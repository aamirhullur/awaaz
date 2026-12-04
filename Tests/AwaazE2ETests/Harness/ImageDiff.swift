import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// ADR 0013 D159
nonisolated struct PixelImage: Equatable, Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4, "RGBA needs four bytes a pixel")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    init(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) {
        self.init(
            width: width, height: height,
            pixels: Array([red, green, blue, 255].repeated(width * height)))
    }

    // ADR 0013 D160
    init(_ image: CGImage, width: Int, redacting fraction: CGRect? = nil) {
        let scaledHeight = max(
            1, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
        var bytes = [UInt8](repeating: 0, count: width * scaledHeight * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: scaledHeight,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: scaledHeight))
            if let fraction {
                let rect = CGRect(
                    x: fraction.minX * CGFloat(width),
                    y: (1 - fraction.maxY) * CGFloat(scaledHeight),
                    width: fraction.width * CGFloat(width),
                    height: fraction.height * CGFloat(scaledHeight)
                ).integral.insetBy(dx: -1, dy: -1)
                context.setFillColor(gray: 0.5, alpha: 1)
                context.fill(rect)
            }
        }
        self.init(width: width, height: scaledHeight, pixels: bytes)
    }

    var cgImage: CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    var png: Data? {
        guard let cgImage else { return nil }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, cgImage, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func read(_ url: URL) -> PixelImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return PixelImage(image, width: image.width)
    }
}

nonisolated extension Array {
    fileprivate func repeated(_ times: Int) -> [Element] {
        Array((0..<times).map { _ in self }.joined())
    }
}

// ADR 0013 D161
nonisolated enum ImageDiff {
    struct Result: Equatable, Sendable {
        // ADR 0013 D162
        let meanDifference: Double
        let changedFraction: Double
        // ADR 0013 D163
        let sameSize: Bool

        func passes(_ tolerance: Tolerance) -> Bool {
            sameSize && meanDifference <= tolerance.meanDifference
                && changedFraction <= tolerance.changedFraction
        }
    }

    // ADR 0013 D164
    struct Tolerance: Equatable, Sendable {
        var meanDifference: Double
        var changedFraction: Double

        static let screen = Tolerance(meanDifference: 0.02, changedFraction: 0.04)
    }

    static let width = 320

    // ADR 0013 D165
    static let changedThreshold = 0.12

    static func compare(_ a: PixelImage, _ b: PixelImage) -> Result {
        guard a.width == b.width, a.height == b.height else {
            return Result(meanDifference: 1, changedFraction: 1, sameSize: false)
        }
        var total = 0
        var changed = 0
        let threshold = Int(changedThreshold * 255)
        let count = a.width * a.height
        for pixel in 0..<count {
            var most = 0
            for channel in 0..<3 {
                let index = pixel * 4 + channel
                let difference = abs(Int(a.pixels[index]) - Int(b.pixels[index]))
                total += difference
                most = max(most, difference)
            }
            if most > threshold { changed += 1 }
        }
        return Result(
            meanDifference: count == 0 ? 0 : Double(total) / Double(count * 3 * 255),
            changedFraction: count == 0 ? 0 : Double(changed) / Double(count), sameSize: true)
    }

    static func difference(_ a: PixelImage, _ b: PixelImage) -> PixelImage? {
        guard a.width == b.width, a.height == b.height else { return nil }
        var pixels = [UInt8](repeating: 255, count: a.pixels.count)
        for index in stride(from: 0, to: a.pixels.count, by: 4) {
            for channel in 0..<3 {
                let difference = abs(
                    Int(a.pixels[index + channel]) - Int(b.pixels[index + channel]))
                pixels[index + channel] = UInt8(min(255, difference * 4))
            }
        }
        return PixelImage(width: a.width, height: a.height, pixels: pixels)
    }
}
