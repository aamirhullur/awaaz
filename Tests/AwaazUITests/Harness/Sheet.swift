import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Review sheets for a person to look at: a snapshot's before, after and diff side by side, and
/// a strip of numbered, timed frames of a motion. Every image is scaled up with nearest
/// neighbour sampling, so a 1 or 2 pixel change is a block a reviewer sees rather than a blur.
/// `script/snapshot-review.sh` and `script/motion-strip.sh` compile this file with
/// `script/sheet/main.swift`; the UI tests' `Offscreen.frames` writes its strips through it.
nonisolated enum Sheet {
    /// A picture in 8 bit RGBA, premultiplied, sRGB, rows top to bottom.
    struct Pixels {
        let width: Int
        let height: Int
        var bytes: [UInt8]

        init(width: Int, height: Int) {
            self.width = width
            self.height = height
            bytes = [UInt8](repeating: 0, count: width * height * 4)
        }

        init(_ image: CGImage) {
            self.init(width: image.width, height: image.height)
            let (width, height) = (width, height)
            bytes.withUnsafeMutableBytes { buffer in
                guard
                    let context = CGContext(
                        data: buffer.baseAddress, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: width * 4, space: Sheet.space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }

        func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
            guard x < width, y < height else { return (0, 0, 0, 0) }
            let index = (y * width + x) * 4
            return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
        }

        var image: CGImage? {
            let data = Data(bytes)
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: Sheet.space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    /// Where two pictures differ: how many pixels, and the box around them, top-left origin.
    struct Difference {
        let changed: Int
        let box: CGRect?
        let map: Pixels
    }

    /// Compares two pictures pixel by pixel over the larger of their sizes; a pixel only one
    /// of them covers counts as changed. The map shows the after picture faded, with every
    /// changed pixel in red.
    static func difference(_ before: Pixels, _ after: Pixels) -> Difference {
        let width = max(before.width, after.width)
        let height = max(before.height, after.height)
        var map = Pixels(width: width, height: height)
        var changed = 0
        var (minX, minY, maxX, maxY) = (width, height, -1, -1)
        for y in 0..<height {
            for x in 0..<width {
                let old = before.pixel(x, y)
                let new = after.pixel(x, y)
                let index = (y * width + x) * 4
                let covered =
                    x < before.width && y < before.height && x < after.width
                    && y < after.height
                if !covered || old != new {
                    changed += 1
                    (minX, minY, maxX, maxY) = (
                        min(minX, x), min(minY, y), max(maxX, x), max(maxY, y)
                    )
                    map.bytes.replaceSubrange(index..<index + 4, with: [255, 0, 40, 255])
                } else {
                    let grey = UInt8((Int(new.0) + Int(new.1) + Int(new.2)) / 3 / 4 + 40)
                    map.bytes.replaceSubrange(index..<index + 4, with: [grey, grey, grey, 255])
                }
            }
        }
        let box =
            changed == 0
            ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return Difference(changed: changed, box: box, map: map)
    }

    /// One snapshot's review: before, after and diff at `scale`, the changed pixels' box
    /// outlined on all three. With no before, a new image, the after picture alone.
    static func review(
        title: String, before: CGImage?, after: CGImage, scale: Int = 3
    ) -> CGImage? {
        let afterPixels = Pixels(after)
        guard let before else {
            return compose(
                title: "\(title)  (new image)",
                panels: [Panel(label: "after", image: after, box: nil)], scale: scale, columns: 1)
        }
        let difference = difference(Pixels(before), afterPixels)
        let summary =
            difference.box.map {
                "\(difference.changed) px changed, box x \(Int($0.minX)) y \(Int($0.minY)) "
                    + "w \(Int($0.width)) h \(Int($0.height)) (1x points)"
            } ?? "no pixel changed"
        return compose(
            title: "\(title)  \(summary)",
            panels: [
                Panel(label: "before", image: before, box: difference.box),
                Panel(label: "after", image: after, box: difference.box),
                Panel(label: "diff", image: difference.map.image, box: difference.box),
            ], scale: scale, columns: after.width * scale * 3 > 2400 ? 1 : 3)
    }

    /// A motion strip: numbered frames left to right, top to bottom, each labelled with its
    /// time, at `scale`.
    static func strip(
        title: String, frames: [(label: String, image: CGImage)], scale: Int = 2,
        maxWidth: Int = 2400
    ) -> CGImage? {
        guard let first = frames.first?.image else { return nil }
        let cell = first.width * scale + gap
        let columns = max(1, min(frames.count, (maxWidth - gap) / max(cell, 1)))
        let panels = frames.enumerated().map { index, frame in
            Panel(label: "#\(index + 1)  \(frame.label)", image: frame.image, box: nil)
        }
        return compose(title: title, panels: panels, scale: scale, columns: columns)
    }

    /// Reads a PNG.
    static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Writes a PNG, making its folder.
    static func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    private struct Panel {
        let label: String
        let image: CGImage?
        let box: CGRect?
    }

    private static let space =
        CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let gap = 16
    private static let labelHeight = 30
    private static let titleHeight = 40
    private static let backdrop = CGColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1)
    private static let ink = CGColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    private static let outline = CGColor(srgbRed: 0, green: 1, blue: 0.9, alpha: 1)

    /// Lays panels out in a grid on a dark backdrop, each scaled with nearest neighbour sampling
    /// and labelled under it, the title above them all.
    private static func compose(
        title: String, panels: [Panel], scale: Int, columns: Int
    ) -> CGImage? {
        let cellWidth = panels.map { ($0.image?.width ?? 0) * scale }.max() ?? 0
        let cellHeight = (panels.map { ($0.image?.height ?? 0) * scale }.max() ?? 0) + labelHeight
        let rows = (panels.count + columns - 1) / columns
        let width = gap + columns * (cellWidth + gap)
        let height = titleHeight + gap + rows * (cellHeight + gap)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        context.setFillColor(backdrop)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Core Graphics counts y from the bottom; everything below is placed from the top.
        func top(_ y: Int, _ h: Int) -> CGFloat { CGFloat(height - y - h) }
        text(title, at: CGPoint(x: CGFloat(gap), y: top(gap / 2, 20)), size: 18, in: context)
        for (index, panel) in panels.enumerated() {
            let x = gap + (index % columns) * (cellWidth + gap)
            let y = titleHeight + gap + (index / columns) * (cellHeight + gap)
            guard let image = panel.image else { continue }
            let w = image.width * scale
            let h = image.height * scale
            let frame = CGRect(x: CGFloat(x), y: top(y, h), width: CGFloat(w), height: CGFloat(h))
            context.draw(image, in: frame)
            if let box = panel.box {
                let pad = CGFloat(scale)
                let rect = CGRect(
                    x: frame.minX + box.minX * CGFloat(scale) - pad,
                    y: frame.maxY - box.maxY * CGFloat(scale) - pad,
                    width: box.width * CGFloat(scale) + 2 * pad,
                    height: box.height * CGFloat(scale) + 2 * pad)
                context.setStrokeColor(outline)
                context.setLineWidth(2)
                context.stroke(rect)
            }
            text(
                panel.label, at: CGPoint(x: CGFloat(x), y: top(y + h + 6, 18)), size: 16,
                in: context)
        }
        return context.makeImage()
    }

    private static func text(
        _ string: String, at point: CGPoint, size: CGFloat, in context: CGContext
    ) {
        let font = CTFontCreateUIFontForLanguage(.system, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font as Any,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: string, attributes: attributes))
        context.textPosition = CGPoint(x: point.x, y: point.y + 4)
        CTLineDraw(line, context)
    }
}
