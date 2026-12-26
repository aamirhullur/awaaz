import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D441
    @MainActor
    @Suite("Mini pill trace")
    struct MiniPillTraces {
        private final class Shown: NSWindow {
            var seen = true
            override var occlusionState: NSWindow.OcclusionState { seen ? .visible : [] }

            func say(_ seen: Bool) {
                self.seen = seen
                NotificationCenter.default.post(
                    name: NSWindow.didChangeOcclusionStateNotification, object: self)
            }
        }

        private struct Fed: View {
            let model: PreviewModel
            var style = TraceStyle.live

            var body: some View {
                MiniPillTrace(levels: model.levels, style: style, isLive: true)
                    .padding(4)
            }
        }

        private static func window(_ identifier: String) -> Shown {
            let window = Shown(
                contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.identifier = NSUserInterfaceItemIdentifier(identifier)
            return window
        }

        private static let ramp = (0..<LevelHistory.capacity).map { Double($0 % 9 + 1) / 10 }

        private static func moved(
            _ style: TraceStyle = .live, _ change: @escaping (PreviewModel) -> Void
        ) throws -> Int {
            let model = PreviewModel()
            model.announce = { _ in }
            model.phase = .listening
            model.push(ramp)
            let frames = Offscreen.frames(
                of: Fed(model: model, style: style), size: .fixed(CGSize(width: 48, height: 24)),
                appearance: .light, change: { change(model) }, every: .milliseconds(40),
                for: .milliseconds(480))
            let images = frames.dropFirst(2).map { Sheet.Pixels($0.image) }
            try #require(images.count >= 3)
            return zip(images, images.dropFirst()).filter {
                Sheet.difference($0, $1).changed > 0
            }.count
        }

        @Test func movesUntilTheWindowSaysItIsHidden() throws {
            #expect(try Self.moved { _ in } > 0)
        }

        @Test func restsWhileTheWindowCannotBeSeen() throws {
            let main = Self.window(WindowID.main)
            #expect(try Self.moved { _ in main.say(false) } == 0)
        }

        @Test func movesAgainOnceTheWindowIsBack() throws {
            let main = Self.window(WindowID.main)
            #expect(
                try Self.moved { _ in
                    main.say(false)
                    main.say(true)
                } > 0)
        }

        @Test func anotherWindowsCoverDoesNotStopIt() throws {
            let other = Self.window("pill")
            #expect(try Self.moved { _ in other.say(false) } > 0)
        }

        @Test func drainsWhileHidden() throws {
            let main = Self.window(WindowID.main)
            #expect(
                try Self.moved(.draining) { model in
                    main.say(false)
                    model.phase = .writing
                } > 0)
        }

        @Test func aHiddenLineStillTakesEachLevel() throws {
            let main = Self.window(WindowID.main)
            let model = PreviewModel()
            model.push([0.2])
            let settled = Offscreen.settled(
                of: Fed(model: model), size: .fixed(CGSize(width: 48, height: 24)),
                appearance: .light,
                change: {
                    main.say(false)
                    model.push([1])
                    RunLoop.main.run(until: Date().addingTimeInterval(0.12))
                    model.push([1])
                },
                mark: { Sheet.Pixels($0).bytes },
                ready: { $0 != $1 })
            #expect(settled != nil, "the hidden line did not take the new levels")
        }
    }
}
