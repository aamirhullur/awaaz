import AppKit
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0013 D293
@MainActor
@Suite("Offscreen UI", .serialized)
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

    // ADR 0013 D436
    @Test func aPageThatScrollsIsDrawnAsATrackpadShowsIt() throws {
        let size = CGSize(width: 300, height: 200)
        let image = try #require(
            Offscreen.image(TallPage(), size: .fixed(size), appearance: .light)
                .cgImage(forProposedRect: nil, context: nil, hints: nil))
        let style = NSScroller.preferredScrollerStyle
        #expect(style == .overlay, "AppKit prefers \(style == .legacy ? "legacy" : "overlay")")
        let pixels = Sheet.Pixels(image)
        let row = pixels.height / 2
        let covered = (0..<pixels.width).filter { x in
            let (red, green, blue, _) = pixels.pixel(x, row)
            return red > 200 && green < 60 && blue < 60
        }
        #expect(
            covered.count == pixels.width,
            "the page covers \(covered.count) of \(pixels.width) px; a legacy scroller took the rest"
        )
    }
}

private struct TallPage: View {
    var body: some View {
        ScrollView {
            Color(red: 1, green: 0, blue: 0).frame(height: 2000)
        }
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
