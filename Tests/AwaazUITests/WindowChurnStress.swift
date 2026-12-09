import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite struct WindowChurnStress {
        static var kept: [NSWindow] = []
        static var idleFocus: [NSWindow] = []
        static var idleRender: [ChurnWindow] = []

        @Test func churn() throws {
            let environment = ProcessInfo.processInfo.environment
            let count = Int(environment["AWAAZ_CHURN"] ?? "") ?? 0
            let mode = environment["AWAAZ_CHURN_MODE"] ?? "fresh"
            for index in 0..<count {
                try autoreleasepool {
                    let focus = Self.focusWindow(mode)
                    let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
                    focus.contentView = text
                    focus.makeFirstResponder(text)
                    let window = Self.renderWindow(mode)
                    let host = NSHostingView(rootView: Text("churn \(index)").padding(8))
                    let frame = CGRect(x: 0, y: 0, width: 160, height: 40)
                    window.setContentSize(frame.size)
                    window.contentView = host
                    host.frame = frame
                    window.becomeKey()
                    window.becomeMain()
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.002))
                    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    window.contentView = nil
                    window.close()
                    switch mode {
                    case "kept":
                        Self.kept.append(focus)
                        Self.kept.append(window)
                    case "pooled":
                        focus.contentView = nil
                        Self.idleFocus.append(focus)
                        Self.idleRender.append(window)
                    default:
                        break
                    }
                }
            }
            print("churned \(count) windows in mode \(mode)")
        }

        static func focusWindow(_ mode: String) -> NSWindow {
            if mode == "pooled", let window = idleFocus.popLast() { return window }
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }

        static func renderWindow(_ mode: String) -> ChurnWindow {
            if mode == "pooled", let window = idleRender.popLast() { return window }
            let window = ChurnWindow(
                contentRect: CGRect(x: 0, y: 0, width: 160, height: 40), styleMask: [.borderless],
                backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            return window
        }
    }
}

final class ChurnWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
