import AppKit
import Foundation
import Testing

extension OffscreenUI {
    // ADR 0013 D399
    @Suite struct TextCheckWarmUp {
        static let key = "AWAAZ_WARM_TEXT_READER"

        static func sample() -> NSImage {
            NSImage(size: NSSize(width: 640, height: 80), flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()
                ("Every line shows in full before the rest." as NSString).draw(
                    at: NSPoint(x: 10, y: 30),
                    withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
                return true
            }
        }

        @Test func warmsTheTextReader() throws {
            guard ProcessInfo.processInfo.environment[Self.key] != nil else { return }
            let read = try TextCheck.lines(in: Self.sample()).joined(separator: " ")
            #expect(read.contains("shows in full"), "read: \(read)")
        }
    }
}
