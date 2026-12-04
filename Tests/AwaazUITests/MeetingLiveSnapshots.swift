import AppKit
import AwaazCore
import AwaazMeetings
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D375
    @MainActor
    @Suite("Meeting live snapshots")
    struct MeetingLive {
        static var excerpt: MeetingExcerpt {
            var excerpt = MeetingExcerpt()
            excerpt.add([
                line(.call, at: 4, "Offline mode ships for every plan on Monday."),
                line(
                    .you, at: 8, "Then the email leads with it, and the pricing page says it twice."
                ),
            ])
            excerpt.add(dictationAt: 12)
            excerpt.add([line(.call, at: 16, "Agreed. Shortcuts get one line at the end.")])
            excerpt.mark(at: 9)
            return excerpt
        }

        static var fullExcerpt: MeetingExcerpt {
            var excerpt = MeetingExcerpt()
            excerpt.add([
                line(.call, at: 4, "Offline mode ships for every plan on Monday, with sync after."),
                line(
                    .you, at: 8, "Then the email leads with it, and the pricing page says it twice."
                ),
                line(
                    .call, at: 12,
                    "Support gets the new help page first, before the release notes go out."),
                line(.you, at: 16, "Good, I will tell support today and send them the draft."),
            ])
            return excerpt
        }

        static func line(_ track: Track, at start: Double, _ text: String) -> HeardLine {
            HeardLine(track: track, start: start, end: start + 2, words: [], text: text, level: 0.3)
        }

        private static let barSize = CGSize(width: 150, height: 28)

        @Test func itemStates() {
            let states: [(String, MeetingStatusLabel.State, Bool, AppFlavor)] = [
                ("recording", .recording(minute: 31), false, .prod),
                ("paused", .paused(minute: 31), false, .prod),
                ("starting", .recording(minute: 0), false, .prod),
                ("long", .recording(minute: 128), false, .prod),
                ("dev", .recording(minute: 31), false, .dev),
                ("open", .recording(minute: 31), true, .dev),
                ("open-paused", .paused(minute: 31), true, .prod),
            ]
            for (name, state, isOpen, flavor) in states {
                Snapshots.assertScreens(
                    MenuBar { MeetingStatusLabel(state: state, isOpen: isOpen, flavor: flavor) },
                    size: .fixed(Self.barSize), named: "item-\(name)")
            }
            Snapshots.assertScreens(
                MenuBar { Image(nsImage: AppStatus.idle.menuBarImage).renderingMode(.template) },
                size: .fixed(Self.barSize), named: "item-ended")
        }

        @Test func markTag() {
            Snapshots.assertScreens(
                MeetingMarkTag(minute: 31)
                    .meetingSurface(radius: Brand.Meeting.tagRadius)
                    .padding(12),
                size: .width(150), named: "tag")
        }

        @Test func panelStates() {
            for isPaused in [false, true] {
                Snapshots.assertScreens(
                    MeetingPanelContent(
                        appName: "Parley", appIcon: nil, minute: 31, isPaused: isPaused,
                        excerpt: Self.excerpt
                    )
                    .meetingSurface(radius: Brand.Meeting.radius)
                    .padding(12),
                    size: .width(Brand.Meeting.width + 24),
                    named: isPaused ? "panel-paused" : "panel-recording")
            }
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.excerpt,
                    markKeys: MarkKeys(
                        faces: [Hotkey.Modifier.control, .option, .shift].map(\.face)
                            + [KeyCapFace(symbol: nil, label: "M", spoken: "M")])
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-dev-keys")
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.fullExcerpt
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-full")
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 0, isPaused: false,
                    excerpt: MeetingExcerpt()
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-empty")
            var yours = MeetingExcerpt()
            yours.add([
                Self.line(
                    .you, at: 8, "Then the email leads with it, and the pricing page says it twice."
                )
            ])
            for (name, excerpt) in [
                ("panel-unheard", yours), ("panel-unheard-empty", MeetingExcerpt()),
            ] {
                Snapshots.assertScreens(
                    MeetingPanelContent(
                        appName: "Parley", appIcon: nil, minute: 2, isPaused: false,
                        excerpt: excerpt, callUnheard: true
                    )
                    .meetingSurface(radius: Brand.Meeting.radius)
                    .padding(12),
                    size: .width(Brand.Meeting.width + 24), named: name)
            }
        }

        // ADR 0011 D383
        @Test func theUnheardRowKeepsThePanelsHeight() {
            for unheard in [false, true] {
                let size = NSHostingView(
                    rootView: MeetingPanelContent(
                        appName: "Parley", appIcon: nil, minute: 2, isPaused: false,
                        excerpt: Self.fullExcerpt, callUnheard: unheard)
                ).fittingSize
                #expect(
                    abs(size.height - Self.restingHeight) < 0.5,
                    "unheard \(unheard): \(size.height), resting \(Self.restingHeight)")
            }
        }

        static var restingHeight: CGFloat {
            NSHostingView(
                rootView: MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 2, isPaused: false,
                    excerpt: MeetingExcerpt())
            ).fittingSize.height
        }

        // ADR 0011 D378
        @Test func aNewLineMovesTheLinesUpAndLeavesTheControls() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = LinesModel(Self.fullExcerpt)
                let frames = Offscreen.frames(
                    of: PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance,
                    change: {
                        model.excerpt.add([Self.line(.call, at: 20, "Then we ship it on Monday.")])
                    },
                    for: .milliseconds(400))
                try Offscreen.writeStrip(
                    frames, named: "meeting-lines-arrive-\(appearance.rawValue)")
                let first = try #require(frames.first?.image)
                let last = try #require(frames.last?.image)
                #expect(
                    Sheet.difference(Sheet.Pixels(first), Sheet.Pixels(last)).changed > 0,
                    "the new line shows")
                let controls = CGRect(
                    x: 0, y: first.height - first.height / 5, width: first.width,
                    height: first.height / 5)
                let resting = Sheet.Pixels(try #require(first.cropping(to: controls)))
                for frame in frames {
                    let moved = Sheet.Pixels(try #require(frame.image.cropping(to: controls)))
                    #expect(
                        Sheet.difference(resting, moved).changed == 0,
                        "the controls stay put at \(frame.elapsed)")
                }
            }
        }

        // ADR 0011 D377
        @Test func pauseAndResumeChangeTheItemAtOnce() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = ItemModel()
                let changes: [(String, MeetingStatusLabel.State)] = [
                    ("pause", .paused(minute: 31)), ("resume", .recording(minute: 31)),
                ]
                for (name, state) in changes {
                    let frames = Offscreen.frames(
                        of: ItemMotion(model: model), size: .fixed(Self.barSize),
                        appearance: appearance, change: { model.state = state },
                        for: .milliseconds(240))
                    try Offscreen.writeStrip(
                        frames, named: "meeting-item-\(name)-\(appearance.rawValue)")
                    let last = Sheet.Pixels(try #require(frames.last?.image))
                    let before = Sheet.Pixels(try #require(frames.first?.image))
                    #expect(Sheet.difference(before, last).changed > 0, "\(name) changes the item")
                    for frame in frames.dropFirst() {
                        let changed = Sheet.difference(Sheet.Pixels(frame.image), last).changed
                        #expect(changed == 0, "\(name) at \(frame.elapsed) is between looks")
                    }
                }
            }
        }
    }
}

private struct MenuBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi")
            content
            Image(systemName: "battery.75percent")
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

@Observable
private final class LinesModel {
    var excerpt: MeetingExcerpt

    init(_ excerpt: MeetingExcerpt) {
        self.excerpt = excerpt
    }
}

private struct PanelMotion: View {
    let model: LinesModel

    var body: some View {
        MeetingPanelContent(
            appName: "Parley", appIcon: nil, minute: 0, isPaused: false, excerpt: model.excerpt
        )
        .meetingSurface(radius: Brand.Meeting.radius)
        .padding(12)
    }
}

@Observable
private final class ItemModel {
    var state = MeetingStatusLabel.State.recording(minute: 31)
}

private struct ItemMotion: View {
    let model: ItemModel

    var body: some View {
        MenuBar { MeetingStatusLabel(state: model.state, flavor: .prod) }
    }
}
