import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image as 8-bit RGBA pixels in sRGB, row by row from the top.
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

    /// One colour everywhere.
    init(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) {
        self.init(
            width: width, height: height,
            pixels: Array([red, green, blue, 255].repeated(width * height)))
    }

    /// `image` drawn at `width` pixels wide, its aspect kept, so screenshots from any display
    /// compare and the references stay small.
    init(_ image: CGImage, width: Int) {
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
        }
        self.init(width: width, height: scaledHeight, pixels: bytes)
    }

    /// The image as a CGImage, for writing it out.
    var cgImage: CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// PNG bytes.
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

    /// Reads a PNG, or any image ImageIO knows, at its own size.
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

/// Compares a screenshot with its reference. Both are scaled to the same small width first, so
/// one pixel of text moving is noise and a page laid out differently is not.
nonisolated enum ImageDiff {
    /// How far apart two images are.
    struct Result: Equatable, Sendable {
        /// The mean difference of every colour channel, 0 for the same image, 1 for black
        /// against white.
        let meanDifference: Double
        /// The share of pixels with a channel more than the threshold apart.
        let changedFraction: Double
        /// Whether the two had the same size; a different size is a failure on its own.
        let sameSize: Bool

        /// Whether the difference is within `tolerance`.
        func passes(_ tolerance: Tolerance) -> Bool {
            sameSize && meanDifference <= tolerance.meanDifference
                && changedFraction <= tolerance.changedFraction
        }
    }

    /// How much two screenshots of the same screen may differ: the date line, the blinking
    /// caret, the now marker and antialiasing move a little between runs.
    struct Tolerance: Equatable, Sendable {
        var meanDifference: Double
        var changedFraction: Double

        static let screen = Tolerance(meanDifference: 0.02, changedFraction: 0.04)
    }

    /// The width screenshots are compared and references stored at.
    static let width = 320

    /// How far apart a channel must be for its pixel to count as changed, out of 1.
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

    /// The pixels that differ, bright on black, for a failure's attachment.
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
