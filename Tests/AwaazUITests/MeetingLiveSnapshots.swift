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

        static let said = [
            "Offline mode ships for every plan on Monday.",
            "Then the email leads with it, and the pricing page says it twice.",
            "Support gets the new help page first, before the release notes go out.",
            "Good.",
            "Shortcuts get one line at the end, after the screenshots.",
            "Can you send the draft before lunch so legal can read it?",
        ]

        static func lines(from start: Int, count: Int) -> [HeardLine] {
            (start..<start + count).map { index in
                line(
                    index.isMultiple(of: 2) ? .call : .you, at: Double(index) * 3,
                    "\(index + 1). \(said[index % said.count])")
            }
        }

        static func manyExcerpt(_ count: Int) -> MeetingExcerpt {
            var excerpt = MeetingExcerpt()
            excerpt.add(lines(from: 0, count: count))
            return excerpt
        }

        static let longLine =
            "So the plan is that offline mode ships for every plan on Monday, the email leads "
            + "with it and says it twice, support gets the new help page first, the release "
            + "notes go out on Tuesday morning, and shortcuts get one line at the very end, "
            + "after the screenshots, so nobody reads them before they have seen the rest."

        static var longExcerpt: MeetingExcerpt {
            var excerpt = MeetingExcerpt()
            excerpt.add([
                line(.you, at: 2, "Can you say the whole plan once more?"),
                line(.call, at: 5, longLine),
            ])
            return excerpt
        }

        private static func line(_ track: Track, at start: Double, _ text: String) -> HeardLine {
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

        // ADR 0011 D386
        @Test func savedCard() {
            for (name, marks) in [("marks", 3), ("plain", 0)] {
                Snapshots.assertScreens(
                    SavedCard(saved: SavedMeeting(id: UUID(), duration: 46 * 60, marks: marks))
                        .meetingSurface(radius: Brand.Meeting.radius)
                        .padding(12),
                    size: .width(Brand.Meeting.cardWidth + 24), named: "saved-\(name)")
            }
        }

        // ADR 0017 D56
        static var standInIcon: NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
                NSColor(srgbRed: 0.29, green: 0.12, blue: 0.36, alpha: 1).setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14)
                    .fill()
                NSColor(srgbRed: 0.96, green: 0.76, blue: 0.27, alpha: 1).setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 20, dy: 20)).fill()
                return true
            }
        }

        static let longEvent =
            "Quarterly planning review for the Riverbend Conference Bridge rollout across the "
            + "northern and coastal regions"

        // ADR 0017 D56
        static let asks: [(name: String, ask: AskCard.Ask, hasIcon: Bool)] = [
            (
                "parley",
                AskCard.Ask(
                    bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley"),
                false
            ),
            (
                "meet",
                AskCard.Ask(
                    bundleID: "com.example.ember", call: "Google Meet call",
                    ruleName: "Google Meet"),
                false
            ),
            (
                "huddle",
                AskCard.Ask(bundleID: "com.example.ember", call: "Slack huddle", ruleName: "Slack"),
                true
            ),
            (
                "event",
                AskCard.Ask(
                    bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley",
                    event: "Design review"),
                false
            ),
            (
                "long",
                AskCard.Ask(
                    bundleID: "com.example.longname",
                    call: "Riverbend Conference Bridge Enterprise call",
                    ruleName: "Riverbend Conference Bridge Enterprise"),
                false
            ),
            (
                "longEvent",
                AskCard.Ask(
                    bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley",
                    event: longEvent),
                true
            ),
            (
                "plain",
                AskCard.Ask(
                    bundleID: "com.example.ember", call: "Ember call", ruleName: "Ember",
                    takesAlways: false),
                false
            ),
        ]

        // ADR 0017 D56
        static let notices: [(name: String, title: String, hasIcon: Bool)] = [
            ("huddle", KeepingNotice.title(call: "Slack huddle", event: nil), true),
            ("event", KeepingNotice.title(call: "Parley call", event: "Design review"), true),
            (
                "long",
                KeepingNotice.title(
                    call: "Riverbend Conference Bridge Enterprise call", event: nil),
                false
            ),
            ("longEvent", KeepingNotice.title(call: "Parley call", event: longEvent), true),
        ]

        // ADR 0011 D387
        @Test func askCard() {
            for (name, ask, hasIcon) in Self.asks {
                Snapshots.assertScreens(
                    AskCard(ask: ask, icon: hasIcon ? Self.standInIcon : nil)
                        .meetingSurface(radius: Brand.Meeting.radius)
                        .padding(12),
                    size: .width(Brand.Meeting.askWidth + 24), named: "ask-\(name)")
            }
        }

        // ADR 0017 D56
        @Test func keepingNotice() {
            for (name, title, hasIcon) in Self.notices {
                Snapshots.assertScreens(
                    KeepingNotice(title: title, icon: hasIcon ? Self.standInIcon : nil)
                        .meetingSurface(radius: Brand.Meeting.radius)
                        .padding(12),
                    size: .width(Brand.Meeting.askWidth + 24), named: "keeping-\(name)")
            }
        }

        // ADR 0011 D396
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
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.manyExcerpt(40)
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-many")
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.longExcerpt
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-long-line")
        }

        // ADR 0011 D423
        @Test(arguments: [
            ("panel-titled", "Kestrel weekly sync"),
            ("panel-titled-long", "Planning the spring release with design, support and partners"),
        ])
        func aPanelNamedByTheCalendar(name: String, title: String) {
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.excerpt, title: title
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: name)
        }

        // ADR 0011 D397
        static var namedExcerpt: MeetingExcerpt {
            var excerpt = Self.excerpt
            excerpt.add([line(.call, at: 20, "And the release notes go out on Tuesday.")])
            _ = excerpt.name(
                by: MeetMarks([
                    .init(name: "Tamsin Rook", start: 4, end: 6),
                    .init(name: "Odile Fenwick", start: 16, end: 18),
                ]))
            return excerpt
        }

        static let crowd: [String] =
            [
                "Maximiliana Oyelaran-Featherstonehaugh", "Odile Fenwick", "Odile Marsh",
                "Zo\u{EB} \u{C5}ngstr\u{F6}m",
            ]
            + ["Ash", "Bea", "Cole", "Dara", "Eli", "Fen", "Gus", "Hale"].flatMap { first in
                ["Abbot", "Birch", "Crane", "Dunmore", "Ellery", "Frost", "Gale"].map {
                    "\(first) \($0)"
                }
            }

        static var crowdedExcerpt: MeetingExcerpt {
            var excerpt = MeetingExcerpt()
            excerpt.add([
                line(.call, at: 2, "Can everyone hear me now?"),
                line(.call, at: 6, "Yes, loud and clear."),
                line(.call, at: 10, "Same here, though the room is echoing a little."),
                line(.you, at: 14, "Let us start with the launch."),
                line(.call, at: 18, "Hello?"),
            ])
            _ = excerpt.name(
                by: MeetMarks([
                    .init(name: crowd[0], start: 2, end: 4),
                    .init(name: crowd[1], start: 6, end: 8),
                    .init(name: crowd[2], start: 10, end: 12),
                ]))
            return excerpt
        }

        // ADR 0011 D397
        @Test func panelWithMeetNames() {
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Google Meet", appIcon: nil, minute: 12, isPaused: false,
                    excerpt: Self.namedExcerpt,
                    people: ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"]
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-names")
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Google Meet", appIcon: nil, minute: 3, isPaused: false,
                    excerpt: Self.crowdedExcerpt, people: Self.crowd
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-names-crowded")
            Snapshots.assertScreens(
                MeetingPanelContent(
                    appName: "Google Meet", appIcon: nil, minute: 3, isPaused: false,
                    excerpt: Self.crowdedExcerpt, people: [Self.crowd[0]]
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), named: "panel-names-one-long")
        }

        // ADR 0011 D397
        @Test func aNameArrivingChangesOnlyTheName() throws {
            for scrolledUp in [false, true] {
                let model = LinesModel(Self.manyExcerpt(40))
                try Offscreen.host(
                    PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: .light
                ) { host in
                    let scroll = try #require(PanelScroll(host))
                    if scrolledUp {
                        scroll.wheel(by: 300)
                        try #require(PanelScroll.pump(host) { !scroll.isAtBottom })
                    }
                    let before = try #require(PanelScroll.still(host))
                    let place = scroll.offset
                    let named = model.excerpt.name(
                        by: MeetMarks([.init(name: "Maximiliana Oyelaran", start: 0, end: 200)]))
                    try #require(named)
                    for _ in 0..<5 { PanelScroll.turn(host) }
                    let after = try #require(PanelScroll.still(host))
                    #expect(abs(scroll.offset - place) < 1, "the lines stay where they were")
                    let pixels = Sheet.Pixels(after)
                    let changed = Sheet.difference(Sheet.Pixels(before), pixels)
                    let box = try #require(changed.box, "the names show")
                    let scale = Double(pixels.width) / (Brand.Meeting.width + 24)
                    #expect(
                        box.width <= Brand.Meeting.speakerWidth * scale,
                        "only the speaker column changes, no line moves or rewraps: \(box)")
                }
            }
        }

        // ADR 0011 D384
        @Test(.readsText) func aLongLineShowsInFull() throws {
            let image = Offscreen.image(
                MeetingPanelContent(
                    appName: "Parley", appIcon: nil, minute: 31, isPaused: false,
                    excerpt: Self.longExcerpt
                )
                .meetingSurface(radius: Brand.Meeting.radius)
                .padding(12),
                size: .width(Brand.Meeting.width + 24), appearance: .light)
            let read = try TextCheck.lines(in: image).joined(separator: " ")
            #expect(try TextCheck.truncatedLines(in: image).isEmpty)
            #expect(
                read.contains("before they have seen the rest."), "the line's end shows: \(read)")
        }

        // ADR 0011 D384
        @Test func scrolledUpTheLinesStayPutUntilThePersonComesBack() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = LinesModel(Self.manyExcerpt(40))
                try Offscreen.host(
                    PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance
                ) { host in
                    let scroll = try #require(PanelScroll(host), "the lines scroll")
                    #expect(scroll.isAtBottom, "the panel opens at the newest line")

                    scroll.wheel(by: 4000)
                    try #require(
                        PanelScroll.pump(host) { scroll.offset < 1 },
                        "the person scrolled to the first line")
                    let before = try #require(PanelScroll.still(host))

                    let grown = scroll.document
                    model.excerpt.add(Self.lines(from: 40, count: 3))
                    try #require(PanelScroll.pump(host) { scroll.document != grown })
                    let after = try #require(PanelScroll.still(host))
                    #expect(scroll.offset < 1, "new lines leave the place alone")
                    #expect(
                        Sheet.difference(Sheet.Pixels(before), Sheet.Pixels(after)).changed == 0,
                        "nothing on screen moves as lines arrive below")
                    Snapshots.assertImage(
                        NSImage(cgImage: after, size: host.bounds.size),
                        named: "panel-scrolled-up-\(appearance.rawValue)")

                    scroll.wheel(by: -40000)
                    #expect(
                        PanelScroll.pump(host) { scroll.isAtBottom },
                        "the person scrolls back to the newest line")
                    let back = try #require(PanelScroll.still(host))

                    let caught = scroll.document
                    model.excerpt.add([
                        Self.line(.you, at: 129, "44. Good."),
                        Self.line(.call, at: 132, "45. Done."),
                    ])
                    #expect(
                        PanelScroll.pump(host) { scroll.document > caught && scroll.isAtBottom },
                        "the lines follow again")
                    let followed = try #require(PanelScroll.still(host))
                    #expect(
                        Sheet.difference(Sheet.Pixels(back), Sheet.Pixels(followed)).changed > 0,
                        "the new lines show")
                    let spot = scroll.latestSpot(in: host)
                    let opened = try Offscreen.host(
                        PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                        appearance: appearance
                    ) { fresh in
                        try #require(PanelScroll.still(fresh))
                    }
                    let gone = Sheet.difference(
                        Sheet.Pixels(try #require(opened.cropping(to: spot))),
                        Sheet.Pixels(try #require(followed.cropping(to: spot))))
                    #expect(
                        gone.changed == 0, "back at the bottom, nothing is drawn where Latest sat")
                }
            }
        }

        // ADR 0011 D384
        // ADR 0011 D384
        @Test func aTouchThatLiftsWithoutScrollingKeepsTheNewestLineInView() throws {
            let model = LinesModel(Self.manyExcerpt(40))
            try Offscreen.host(
                PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                try #require(scroll.isAtBottom)
                scroll.wheel(by: 0, phase: .began)
                PanelScroll.turn(host)
                let grown = scroll.document
                model.excerpt.add(Self.lines(from: 40, count: 3))
                try #require(PanelScroll.pump(host) { scroll.document != grown })
                PanelScroll.turn(host)
                scroll.wheel(by: 0, phase: .ended)
                _ = PanelScroll.still(host)
                #expect(
                    scroll.isAtBottom, "the lines that came while the fingers rested are in view")

                let before = scroll.document
                model.excerpt.add(Self.lines(from: 43, count: 1))
                try #require(PanelScroll.pump(host) { scroll.document != before })
                _ = PanelScroll.still(host)
                #expect(scroll.isAtBottom, "and the list follows the next line")
            }
        }

        @Test func aTrackpadScrollUpStaysWhereThePersonLeftIt() throws {
            let model = LinesModel(Self.manyExcerpt(40))
            try Offscreen.host(
                PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                try #require(scroll.isAtBottom)
                scroll.wheel(by: 0, phase: .began)
                for _ in 0..<5 {
                    PanelScroll.turn(host)
                    scroll.wheel(by: 30, phase: .changed)
                }
                PanelScroll.turn(host)
                scroll.wheel(by: 0, phase: .ended)
                _ = PanelScroll.still(host)
                #expect(!scroll.isAtBottom, "the list stays where the person left it")

                let place = scroll.offset
                let grown = scroll.document
                model.excerpt.add(Self.lines(from: 40, count: 1))
                try #require(PanelScroll.pump(host) { scroll.document != grown })
                _ = PanelScroll.still(host)
                #expect(abs(scroll.offset - place) < 1, "a new line lands below what is read")
            }
        }

        static var mixedExcerpt: MeetingExcerpt {
            let long = said[1...2].joined(separator: " ") + " " + said[4]
            var excerpt = MeetingExcerpt()
            excerpt.add(
                (0..<3000).map { index in
                    index.isMultiple(of: 2)
                        ? line(.call, at: Double(index) * 3, "\(index + 1). \(long)")
                        : line(.you, at: Double(index) * 3, "Yes.")
                })
            return excerpt
        }

        // ADR 0011 D384
        @Test func oneNotchUpALongMixedCallStopsFollowing() throws {
            let model = LinesModel(Self.mixedExcerpt)
            try Offscreen.host(
                PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                try #require(scroll.isAtBottom)
                let bottom = scroll.offset
                scroll.notch()
                #expect(
                    PanelScroll.pump(host) { !scroll.isAtBottom }, "one notch moves the lines up")
                _ = PanelScroll.still(host)
                #expect(
                    !scroll.isAtBottom,
                    "nothing snaps back, moved \(bottom - scroll.offset) pt from the bottom")

                let place = scroll.offset
                let grown = scroll.document
                model.excerpt.add([Self.line(.call, at: 9000, "Yes.")])
                try #require(PanelScroll.pump(host) { scroll.document != grown })
                _ = PanelScroll.still(host)
                #expect(abs(scroll.offset - place) < 1, "the lines stopped following")
            }
        }

        // ADR 0011 D384
        @Test
        func latestFromTheTopOfALongMixedCallRestsAtTheBottomAndFollows() throws {
            let model = LinesModel(Self.mixedExcerpt)
            try Offscreen.host(
                PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                scroll.wheel(by: 1_000_000)
                try #require(PanelScroll.pump(host) { scroll.offset < 1 }, "at the first line")
                _ = PanelScroll.still(host)
                let frames = PanelScroll.frames(host) { model.presses += 1 }
                try Offscreen.writeStrip(frames, named: "meeting-latest-from-top-light")
                let disc = scroll.latestDisc(in: host)
                let shown = try #require(frames.first?.image.cropping(to: disc))
                let gone = Duration.seconds(Brand.Meeting.fadeOutSeconds) + .milliseconds(90)
                for frame in frames where frame.elapsed >= gone {
                    let spot = try #require(frame.image.cropping(to: disc))
                    let changed = Sheet.difference(Sheet.Pixels(shown), Sheet.Pixels(spot)).changed
                    #expect(
                        changed > Int(disc.width * disc.height) / 2,
                        "Latest shows again at \(frame.elapsed), \(changed) px off its own look")
                }
                #expect(
                    PanelScroll.pump(host) { scroll.isAtBottom }, "Latest reaches the newest line")
                _ = PanelScroll.still(host)
                #expect(
                    scroll.isAtBottom,
                    "it rests within 1 pt of the bottom, \(scroll.document - scroll.view.contentView.bounds.maxY) pt off"
                )
                let grown = scroll.document
                model.excerpt.add([Self.line(.call, at: 9100, "Then we ship it on Friday.")])
                #expect(
                    PanelScroll.pump(host) { scroll.document != grown && scroll.isAtBottom },
                    "the next line is followed")

                _ = PanelScroll.still(host)
                scroll.wheel(by: 400)
                try #require(PanelScroll.pump(host) { !scroll.isAtBottom }, "scrolled up again")
                _ = PanelScroll.still(host)
                model.presses += 1
                #expect(
                    PanelScroll.pump(host) { scroll.isAtBottom },
                    "a second Latest with no new line since the last follow still scrolls")
            }
        }

        // ADR 0011 D384
        @Test(arguments: [false, true])
        func theScrollerScrollsTheLinesBackAndLatestReturns(reduceMotion: Bool) throws {
            let model = LinesModel(Self.manyExcerpt(6))
            try Offscreen.host(
                PanelMotion(model: model, reduceMotion: reduceMotion),
                size: .width(Brand.Meeting.width + 24), appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                let grown = scroll.document
                model.excerpt.add(Self.lines(from: 6, count: 1))
                try #require(
                    PanelScroll.pump(host) { scroll.document > grown && scroll.isAtBottom },
                    "the new line is followed")
                _ = PanelScroll.still(host)
                let scroller = try #require(scroll.view.verticalScroller)
                let range = scroll.document - scroll.view.contentView.bounds.height
                for value in [0.5, 0.2] {
                    scroller.setAccessibilityValue(value as NSNumber)
                    let left = scroll.offset
                    #expect(left < range - LinesFollow.slack, "the scroller moves the lines up")
                    _ = PanelScroll.still(host)
                    #expect(
                        scroll.offset == left,
                        "the lines stay at \(left) where the scroller left them, not \(scroll.offset)"
                    )
                }
                let held = scroll.offset
                let longer = scroll.document
                model.excerpt.add(Self.lines(from: 7, count: 1))
                try #require(PanelScroll.pump(host) { scroll.document != longer })
                _ = PanelScroll.still(host)
                #expect(scroll.offset == held, "a new line lands below and leaves the lines alone")
                model.presses += 1
                #expect(
                    PanelScroll.pump(host) { scroll.isAtBottom }, "Latest reaches the newest line")
                _ = PanelScroll.still(host)
                #expect(scroll.isAtBottom, "Latest rests at the newest line")
            }
        }

        // ADR 0011 D384
        @Test(arguments: [false, true])
        func latestAndANewLineInOneTurnRestAtTheBottomAndFollow(reduceMotion: Bool) throws {
            let model = LinesModel(Self.mixedExcerpt)
            try Offscreen.host(
                PanelMotion(model: model, reduceMotion: reduceMotion),
                size: .width(Brand.Meeting.width + 24), appearance: .light
            ) { host in
                let scroll = try #require(PanelScroll(host))
                scroll.wheel(by: 1_000_000)
                try #require(PanelScroll.pump(host) { scroll.offset < 1 }, "at the first line")
                _ = PanelScroll.still(host)
                model.presses += 1
                model.excerpt.add([Self.line(.call, at: 9100, "Then we ship it on Friday.")])
                #expect(
                    PanelScroll.pump(host) { scroll.isAtBottom }, "Latest reaches the newest line")
                _ = PanelScroll.still(host)
                #expect(
                    scroll.isAtBottom,
                    "it rests within 1 pt of the bottom, \(scroll.document - scroll.view.contentView.bounds.maxY) pt off"
                )
                let grown = scroll.document
                model.excerpt.add([Self.line(.you, at: 9103, "Friday works.")])
                #expect(
                    PanelScroll.pump(host) { scroll.document != grown && scroll.isAtBottom },
                    "the next line is followed")
            }
        }

        // ADR 0011 D384
        @Test func theLinesKeepTheirWrapWhateverScrollerTheMacShows() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = LinesModel(Self.longExcerpt)
                try Offscreen.host(
                    PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance
                ) { host in
                    let scroll = try #require(PanelScroll(host))
                    let overlay = try #require(PanelScroll.still(host))
                    let width = scroll.view.contentView.frame.width
                    scroll.view.scrollerStyle = .legacy
                    let legacy = try #require(PanelScroll.still(host))
                    let name = "meeting-legacy-scroller-\(appearance.rawValue)"
                    if let sheet = Sheet.review(title: name, before: overlay, after: legacy) {
                        try Offscreen.write(sheet, named: name)
                    }
                    #expect(scroll.view.scrollerStyle == .overlay, "the lines take back overlay")
                    #expect(
                        scroll.view.contentView.frame.width == width,
                        "no legacy scroller takes width from the lines")
                    let change = Sheet.difference(Sheet.Pixels(overlay), Sheet.Pixels(legacy))
                    let scale = CGFloat(overlay.width) / host.bounds.width
                    let frame = scroll.view.convert(scroll.view.bounds, to: host)
                    let strip =
                        (frame.maxX
                            - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
                        * scale
                    // ADR 0013 D429
                    #expect(
                        change.box.map { $0.minX >= strip } ?? true,
                        "only the scroller's own strip may change, not the lines: \(change.changed) px in \(String(describing: change.box))"
                    )
                }
            }
        }

        // ADR 0011 D384
        @Test func newLinesAtTheBottomAreFollowed() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = LinesModel(Self.manyExcerpt(40))
                try Offscreen.host(
                    PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance
                ) { host in
                    let scroll = try #require(PanelScroll(host))
                    #expect(scroll.isAtBottom, "the panel opens at the newest line")
                    for index in 40..<46 {
                        let before = scroll.offset
                        let grown = scroll.document
                        model.excerpt.add(Self.lines(from: index, count: 1))
                        #expect(
                            PanelScroll.pump(host) {
                                scroll.document > grown && scroll.isAtBottom
                                    && scroll.offset > before
                            }, "line \(index + 1) is followed")
                    }
                }
                let frames = Offscreen.frames(
                    of: PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance,
                    change: { model.excerpt.add(Self.lines(from: 46, count: 1)) },
                    for: .milliseconds(500))
                try Offscreen.writeStrip(
                    frames, named: "meeting-lines-follow-\(appearance.rawValue)")
            }
        }

        // ADR 0011 D384
        @Test func latestAppearsAsThePersonScrollsUp() throws {
            for appearance in Offscreen.Appearance.allCases {
                let model = LinesModel(Self.manyExcerpt(40))
                let frames = Offscreen.frames(
                    of: PanelMotion(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: appearance,
                    change: { host in PanelScroll(host)?.wheel(by: 60) },
                    for: .milliseconds(400))
                try Offscreen.writeStrip(
                    frames, named: "meeting-latest-appears-\(appearance.rawValue)")
                // ADR 0013 D428
                let covered = try #require(frames.last).elapsed
                #expect(
                    frames.count >= 2 && covered >= .milliseconds(400),
                    "the strip ends at \(covered)")
            }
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

@MainActor
private struct PanelScroll {
    let view: NSScrollView

    init?(_ host: NSView) {
        guard let view = Self.find(in: host) else { return nil }
        self.view = view
    }

    var offset: CGFloat {
        view.contentView.bounds.origin.y
    }

    var isAtBottom: Bool {
        let document = view.documentView?.frame.height ?? 0
        return view.contentView.bounds.maxY >= document - 1
    }

    func wheel(by points: Int32, phase: CGScrollPhase? = nil) {
        let event = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points,
            wheel2: 0, wheel3: 0)
        if let phase {
            event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event?.setIntegerValueField(
                .scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        }
        Self.pin(in: view)?.wheeled(
            by: CGFloat(points), precise: phase != nil, began: phase == .began)
        view.scrollWheel(with: event.flatMap(NSEvent.init(cgEvent:)) ?? NSEvent())
    }

    func notch() {
        let event = CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0,
            wheel3: 0)
        Self.pin(in: view)?.wheeled(by: 1)
        view.scrollWheel(with: event.flatMap(NSEvent.init(cgEvent:)) ?? NSEvent())
    }

    private static func pin(in view: NSView) -> OverlayScroller.Pin? {
        if let pin = view as? OverlayScroller.Pin { return pin }
        return view.subviews.lazy.compactMap(pin(in:)).first
    }

    static func turn(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.016))
    }

    var document: CGFloat {
        view.documentView?.frame.height ?? 0
    }

    func latestSpot(in host: NSView) -> CGRect {
        let lines = host.convert(view.bounds, from: view)
        let bottom = host.isFlipped ? lines.maxY : host.bounds.height - lines.minY
        let reach = Brand.Meeting.latestSize / 2 + Brand.Meeting.latestShadowRadius + 2
        let top = bottom - Brand.Meeting.latestInset - Brand.Meeting.latestSize - 4
        return CGRect(x: lines.midX - reach, y: top, width: reach * 2, height: bottom - 2 - top)
            .integral
    }

    func latestDisc(in host: NSView) -> CGRect {
        let lines = host.convert(view.bounds, from: view)
        let bottom = host.isFlipped ? lines.maxY : host.bounds.height - lines.minY
        let middle = bottom - Brand.Meeting.latestInset - Brand.Meeting.latestSize / 2
        let side = Brand.Meeting.latestSize / 2
        return CGRect(x: lines.midX - side / 2, y: middle - side / 2, width: side, height: side)
            .integral
    }

    @discardableResult
    static func pump(_ host: NSView, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            host.layoutSubtreeIfNeeded()
            if done() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return done()
    }

    static func still(_ host: NSView) -> CGImage? {
        var last = image(of: host)
        for _ in 0..<40 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            host.layoutSubtreeIfNeeded()
            let next = image(of: host)
            if let last, let next,
                Sheet.difference(Sheet.Pixels(last), Sheet.Pixels(next)).changed == 0
            {
                return next
            }
            last = next
        }
        return last
    }

    static func image(of host: NSView) -> CGImage? {
        Offscreen.draw(host).cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static func frames(
        _ host: NSView, for span: Duration = .milliseconds(700), change: () -> Void
    ) -> [Offscreen.Frame] {
        var frames = image(of: host).map { [Offscreen.Frame(elapsed: .zero, image: $0)] } ?? []
        let clock = ContinuousClock()
        let start = clock.now
        change()
        // ADR 0013 D428
        var elapsed = Duration.zero
        while elapsed < span {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
            let next = image(of: host)
            elapsed = clock.now - start
            if let next {
                frames.append(Offscreen.Frame(elapsed: elapsed, image: next))
            }
        }
        return frames
    }

    private static func find(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(find(in:)).first
    }
}

@Observable
private final class LinesModel {
    var excerpt: MeetingExcerpt
    var presses = 0

    init(_ excerpt: MeetingExcerpt) {
        self.excerpt = excerpt
    }
}

private struct PanelMotion: View {
    let model: LinesModel
    var reduceMotion = false

    var body: some View {
        MeetingPanelContent(
            appName: "Parley", appIcon: nil, minute: 0, isPaused: false, excerpt: model.excerpt
        )
        .meetingSurface(radius: Brand.Meeting.radius)
        .padding(12)
        .environment(\.latestPresses, model.presses)
        .environment(\._accessibilityReduceMotion, reduceMotion)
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
