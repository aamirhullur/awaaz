import AppKit
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0013 D293
@MainActor
@Suite("Offscreen UI", .serialized, .closesItsWindows)
struct OffscreenUI {
    // ADR 0013 D294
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

    // ADR 0011 D353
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

    // ADR 0013 D295
    @Test func rendersAsTheKeyWindow() {
        let seen = SeenState()
        _ = Offscreen.image(
            ControlStateProbe(seen: seen), size: .fixed(CGSize(width: 40, height: 40)),
            appearance: .light)
        #expect(seen.state == .key)
        #expect(NSApplication.shared.keyWindow == nil)
    }
}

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
