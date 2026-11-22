import AppKit
import SwiftUI

// ADR 0011 D314
enum AppIcon {
    static let image: NSImage = bundled() ?? fallback()

    private static func bundled() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    // ADR 0011 D315
    private static func fallback() -> NSImage {
        let side = Brand.Window.onboardingIconSize
        let size = NSSize(width: side, height: side)
        return NSImage(size: size, flipped: false) { rect in
            let plate = rect.insetBy(dx: side * 0.1, dy: side * 0.1)
            let path = NSBezierPath(
                roundedRect: plate, xRadius: plate.width * 0.22, yRadius: plate.width * 0.22)
            NSGradient(starting: Self.plateBottom, ending: Self.plateTop)?.draw(in: path, angle: 90)
            let markSide = plate.width * 0.58
            let markRect = NSRect(
                x: plate.midX - markSide / 2, y: plate.midY - markSide / 2,
                width: markSide, height: markSide)
            tinted(MenuBarIcon.idle, with: NSColor(Brand.Color.listening)).draw(in: markRect)
            return true
        }
    }

    private static func tinted(_ template: NSImage, with color: NSColor) -> NSImage {
        NSImage(size: template.size, flipped: false) { rect in
            template.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    private static let plateTop = NSColor(
        srgbRed: 0x34 / 255, green: 0x31 / 255, blue: 0x2D / 255, alpha: 1)
    private static let plateBottom = NSColor(
        srgbRed: 0x1E / 255, green: 0x1C / 255, blue: 0x1A / 255, alpha: 1)
}
