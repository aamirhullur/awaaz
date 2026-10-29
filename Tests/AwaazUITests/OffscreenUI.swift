import AppKit
import SwiftUI
import Testing

@testable import Awaaz

/// Every offscreen UI test, one at a time: a render turns the main run loop, and two renders
/// interleaving there would lay each other's views out. The suites are nested in this one.
@MainActor
@Suite("Offscreen UI", .serialized)
struct OffscreenUI {
    /// The process never becomes an app with a Dock icon or a menu bar, never takes the focus,
    /// and never shows a window, after a render of the busiest screen in both appearances.
    @Test func neverShowsAWindowOrTakesFocus() async throws {
        try await UIWorld.run { world in
            world.appState.page = .takes
            for appearance in Offscreen.Appearance.allCases {
                _ = Offscreen.image(
                    world.environment(MainWindow()), size: .fixed(CGSize(width: 980, height: 680)),
                    appearance: appearance)
            }
        }
        let application = NSApplication.shared
        #expect(application.activationPolicy() == .prohibited)
        #expect(!application.isActive)
        #expect(application.windows.allSatisfy { !$0.isVisible })
        #expect(application.keyWindow == nil)
        #expect(application.mainWindow == nil)
    }

    /// The journal draws its own selection: its table's highlight is off, turned off once
    /// from behind the list rather than by every row.
    @Test func theTakesListDrawsNoSelectionHighlightOfItsOwn() async throws {
        try await UIWorld.run { world in
            world.appState.page = .takes
            Offscreen.host(
                world.environment(MainWindow()), size: .fixed(CGSize(width: 980, height: 680)),
                appearance: .light
            ) { host in
                func tables(in view: NSView) -> [NSTableView] {
                    if let table = view as? NSTableView { return [table] }
                    return view.subviews.flatMap(tables(in:))
                }
                let all = tables(in: host)
                #expect(all.count == 3, "the sidebar's two lists and the journal")
                #expect(all.allSatisfy { $0.selectionHighlightStyle == .none })
            }
        }
    }

    /// A render draws as the key window of an active app, so controls show their active
    /// colours, while the app itself still has no key window.
    @Test func rendersAsTheKeyWindow() {
        let seen = SeenState()
        _ = Offscreen.image(
            ControlStateProbe(seen: seen), size: .fixed(CGSize(width: 40, height: 40)),
            appearance: .light)
        #expect(seen.state == .key)
        #expect(NSApplication.shared.keyWindow == nil)
    }
}

/// The control state the probe's body last read.
@MainActor
private final class SeenState {
    var state: ControlActiveState?
}

private struct ControlStateProbe: View {
    let seen: SeenState
    @Environment(\.controlActiveState) private var state

    var body: some View {
        seen.state = state
        return Color.clear
    }
}
