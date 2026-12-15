import AppKit
import CoreGraphics

@testable import Awaaz

// ADR 0013 D438
@MainActor
final class DrawnAppIcons {
    nonisolated enum Mark: Sendable {
        case bars
        case dot
        case square
        case plus
        case ring
        case triangle
    }

    nonisolated struct Drawn: Sendable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let mark: Mark

        static let side = 64

        func image() -> NSImage? {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: nil, width: Self.side, height: Self.side, bitsPerComponent: 8,
                    bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            let tile = CGRect(x: 4, y: 4, width: 56, height: 56)
            context.addPath(
                CGPath(roundedRect: tile, cornerWidth: 14, cornerHeight: 14, transform: nil))
            context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
            context.fillPath()
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.setStrokeColor(CGColor(gray: 1, alpha: 1))
            context.setLineWidth(5)
            switch mark {
            case .bars:
                context.fill([
                    CGRect(x: 16, y: 40, width: 32, height: 5),
                    CGRect(x: 16, y: 30, width: 32, height: 5),
                    CGRect(x: 16, y: 20, width: 20, height: 5),
                ])
            case .dot:
                context.fillEllipse(in: CGRect(x: 20, y: 20, width: 24, height: 24))
            case .square:
                context.stroke(CGRect(x: 19, y: 19, width: 26, height: 26))
            case .plus:
                context.fill([
                    CGRect(x: 29, y: 16, width: 6, height: 32),
                    CGRect(x: 16, y: 29, width: 32, height: 6),
                ])
            case .ring:
                context.strokeEllipse(in: CGRect(x: 18, y: 18, width: 28, height: 28))
            case .triangle:
                context.addLines(between: [
                    CGPoint(x: 23, y: 18), CGPoint(x: 23, y: 46), CGPoint(x: 46, y: 32),
                ])
                context.closePath()
                context.fillPath()
            }
            guard let image = context.makeImage() else { return nil }
            return NSImage(cgImage: image, size: NSSize(width: 32, height: 32))
        }
    }

    static let set: [String: Drawn] = [
        E2EFixture.mail.bundleID: Drawn(red: 0.27, green: 0.35, blue: 0.80, mark: .bars),
        E2EFixture.messages.bundleID: Drawn(red: 0.10, green: 0.60, blue: 0.58, mark: .dot),
        E2EFixture.textEdit.bundleID: Drawn(red: 0.42, green: 0.46, blue: 0.52, mark: .square),
        E2EFixture.notes.bundleID: Drawn(red: 0.86, green: 0.58, blue: 0.12, mark: .plus),
        E2EFixture.safari.bundleID: Drawn(red: 0.88, green: 0.38, blue: 0.32, mark: .ring),
        E2EFixture.faceTime.bundleID: Drawn(red: 0.30, green: 0.62, blue: 0.28, mark: .triangle),
    ]

    private(set) var asked: Set<String> = []
    private var drawn: [String: NSImage] = [:]

    var source: AppIcons {
        AppIcons { [self] bundleID in icon(for: bundleID) }
    }

    private func icon(for bundleID: String) -> NSImage? {
        asked.insert(bundleID)
        if let image = drawn[bundleID] { return image }
        let image = Self.set[bundleID]?.image()
        drawn[bundleID] = image
        return image
    }
}
