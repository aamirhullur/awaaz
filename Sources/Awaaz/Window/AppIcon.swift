import AppKit
import SwiftUI

// ADR 0011 D314
enum AppIcon {
    static let image: NSImage =
        Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(
            NSImage.init(contentsOf:)) ?? fallback()

    // ADR 0011 D315
    private static func fallback() -> NSImage {
        let side = Brand.Window.onboardingIconSize
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let plate = rect.insetBy(dx: side * 0.1, dy: side * 0.1)
            let path = NSBezierPath(
                roundedRect: plate, xRadius: plate.width * 0.22, yRadius: plate.width * 0.22)
            NSGradient(
                starting: Brand.Color.srgb(0x1E1C1A), ending: Brand.Color.srgb(0x34312D)
            )?.draw(in: path, angle: 90)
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
}
