import AppKit
import Foundation
import Testing

extension OffscreenUI {
    // ADR 0013 D399
    @Suite struct TextCheckWarmUp {
        nonisolated static let key = "AWAAZ_WARM_TEXT_READER"
        nonisolated static let warmed = "TextCheckWarmUp: the text reader read a line"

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

        @Test(
            .readsText,
            .enabled(
                if: ProcessInfo.processInfo.environment[OffscreenUI.TextCheckWarmUp.key] != nil,
                "only script/verify.py runs the warm-up, before the UI shards"))
        func warmsTheTextReader() throws {
            let read = try TextCheck.lines(in: Self.sample()).joined(separator: " ")
            try #require(read.contains("shows in full"), "read: \(read)")
            FileHandle.standardError.write(Data((Self.warmed + "\n").utf8))
        }
    }
}
