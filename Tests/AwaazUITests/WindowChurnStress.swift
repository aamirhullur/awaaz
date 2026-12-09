import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite struct WindowChurnStress {
        static var kept: [NSWindow] = []

        @Test func churn() throws {
            let environment = ProcessInfo.processInfo.environment
            let count = Int(environment["AWAAZ_CHURN"] ?? "") ?? 0
            let mode = environment["AWAAZ_CHURN_MODE"] ?? "unclosed"
            for index in 0..<count {
                try autoreleasepool {
                    let focus = NSWindow(
                        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
                        styleMask: [.borderless], backing: .buffered, defer: true)
                    focus.isReleasedWhenClosed = false
                    let text = FixableTextView(usingTextLayoutManager: false)
                    text.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
                    focus.contentView = text
                    text.wantsFocus = true
                    NotificationCenter.default.post(
                        name: NSWindow.didBecomeKeyNotification, object: focus)
                    let window = ChurnWindow(
                        contentRect: CGRect(x: 0, y: 0, width: 160, height: 40),
                        styleMask: [.borderless], backing: .buffered, defer: true)
                    window.isReleasedWhenClosed = false
                    window.animationBehavior = .none
                    let host = NSHostingView(rootView: Text("churn \(index)").padding(8))
                    let frame = CGRect(x: 0, y: 0, width: 160, height: 40)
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
                    case "closed":
                        focus.close()
                    case "kept":
                        Self.kept.append(focus)
                        Self.kept.append(window)
                    default:
                        break
                    }
                }
            }
            print("churned \(count) windows in mode \(mode)")
        }

        @Test func probe() {
            let application = NSApplication.shared
            func listed(_ window: NSWindow?) -> Bool {
                application.windows.contains { $0 === window }
            }
            for kind in ["plain", "rendered"] {
                let start = application.windows.count
                var window: NSWindow? = ChurnWindow(
                    contentRect: CGRect(x: 0, y: 0, width: 160, height: 40),
                    styleMask: [.borderless], backing: .buffered, defer: true)
                window?.isReleasedWhenClosed = false
                print(
                    "probe \(kind) made: listed \(listed(window)), windows \(start) to \(application.windows.count), number \(window?.windowNumber ?? 0)"
                )
                let host = NSHostingView(rootView: Text("probe").padding(8))
                window?.contentView = host
                host.frame = CGRect(x: 0, y: 0, width: 160, height: 40)
                if kind == "rendered" {
                    window?.becomeKey()
                    window?.becomeMain()
                    if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                        host.cacheDisplay(in: host.bounds, to: bitmap)
                    }
                }
                print(
                    "probe \(kind) filled: listed \(listed(window)), visible \(window?.isVisible ?? false), number \(window?.windowNumber ?? 0)"
                )
                weak var unclosed = window
                var other: NSWindow? = NSWindow(
                    contentRect: CGRect(x: 0, y: 0, width: 160, height: 40),
                    styleMask: [.borderless], backing: .buffered, defer: true)
                other?.isReleasedWhenClosed = false
                weak var dropped = other
                other = nil
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                print("probe \(kind) a dropped unclosed window is alive: \(dropped != nil)")
                window?.contentView = nil
                window?.close()
                print(
                    "probe \(kind) closed: listed \(listed(window)), visible \(window?.isVisible ?? false)"
                )
                window = nil
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                print(
                    "probe \(kind) a dropped closed window is alive: \(unclosed != nil), windows \(application.windows.count)"
                )
            }
        }
    }
}

final class ChurnWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
