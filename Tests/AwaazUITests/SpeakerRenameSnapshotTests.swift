import AwaazStore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D373
    @MainActor
    @Suite("Speaker rename snapshots")
    struct SpeakerRenameSnapshots {
        @Test func renamePopover() {
            Snapshots.assertScreens(
                Self.inARow(
                    SpeakerRenameView(name: "Speaker 3", lines: 2, rename: { _ in }, cancel: {})),
                size: .width(Brand.Meetings.renameWidth), named: "renamePopover")
        }

        @Test func renamePopoverForThem() {
            Snapshots.assertScreens(
                Self.inARow(
                    SpeakerRenameView(
                        name: "Them", lines: 5, isEveryoneElse: true, rename: { _ in }, cancel: {}
                    )),
                size: .width(Brand.Meetings.renameWidth), named: "renamePopoverThem")
        }

        // ADR 0011 D374
        @Test func aLongNameTruncatesInsideThePane() {
            let long = "Priya Sharma-Venkataraman from the Platform Reliability Team in Bengaluru"
            let people = [
                MeetingConversation.Person(voice: .you, name: "You"),
                MeetingConversation.Person(voice: .speaker(UUID()), name: long),
                MeetingConversation.Person(voice: .them, name: "Them"),
            ]
            let line = VStack(alignment: .leading, spacing: Brand.Spacing.lg) {
                MeetingPeopleLine(
                    people: people, canRename: true, rename: { _, _ in }, accept: { _ in }
                )
                .font(Brand.Journal.meta)
                Button(long) {}
                    .buttonStyle(SpeakerNameButtonStyle(name: long, isOpen: true))
                    .font(Brand.Meetings.speaker)
                    .lineLimit(1)
            }
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.background)
            Snapshots.assertScreens(line, size: .width(Self.narrow), named: "longName")
        }

        @Test func renameName() {
            let names = HStack(spacing: Brand.Spacing.lg) {
                Button("Speaker 3") {}
                    .buttonStyle(SpeakerNameButtonStyle(name: "Speaker 3"))
                Button("Speaker 3") {}
                    .buttonStyle(SpeakerNameButtonStyle(name: "Speaker 3", isOpen: true))
                Button("You") {}
                    .buttonStyle(SpeakerNameButtonStyle(name: "You", isOpen: true))
                    .foregroundStyle(Brand.Color.listening)
                Button("Priya, and ") {}
                    .buttonStyle(SpeakerNameButtonStyle(name: "Priya", isOpen: true))
            }
            .font(Brand.Meetings.speaker)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.background)
            Snapshots.assertScreens(names, size: .width(Self.width), named: "renameName")
        }

        @Test func peopleLineWrapsBetweenNames() {
            let people = ["You", "Priya", "Speaker 3", "Speaker 4", "Natan Halvorsen", "Them"]
                .enumerated().map { index, name in
                    MeetingConversation.Person(
                        voice: index == 0 ? .you : .speaker(UUID()), name: name)
                }
            let line = MeetingPeopleLine(
                people: people, canRename: true, rename: { _, _ in }, accept: { _ in }
            )
            .font(Brand.Journal.meta)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.background)
            Snapshots.assertScreens(line, size: .width(Self.narrow), named: "peopleLineWraps")
        }

        @Test func thePeopleLineKeepsTheListFormat() {
            #expect(
                MeetingPeopleLine.items(of: MeetingPeopleLine.pieces(of: ["You", "Priya", "Dev"]))
                    == [
                        .init(before: "With ", person: 0, after: ", "),
                        .init(person: 1, after: ", and "),
                        .init(person: 2),
                    ])
            #expect(
                MeetingPeopleLine.items(of: MeetingPeopleLine.pieces(of: ["You", "Them"])) == [
                    .init(before: "With ", person: 0, after: " and "), .init(person: 1),
                ])
            #expect(
                MeetingPeopleLine.items(of: MeetingPeopleLine.pieces(of: ["You"])) == [
                    .init(before: "With ", person: 0)
                ])
        }

        // ADR 0011 D402
        @Test func renamePopoverWithASuggestion() {
            Snapshots.assertScreens(
                Self.inARow(
                    SpeakerRenameView(
                        name: "Speaker 2", lines: 4,
                        suggestion: SpeakerSuggestion(
                            suggested: SuggestedName(name: Self.long, reason: .soundsLike),
                            accept: {}),
                        rename: { _ in }, cancel: {})),
                size: .width(Brand.Meetings.renameWidth), named: "renamePopoverSuggestion")
        }

        // ADR 0011 D402
        @Test func aLongReasonMakesThePopoverTallerInARowOfOneLine() {
            #expect(
                Self.height(Self.said(.thanked, "Thanks, Tom"))
                    > Self.height(Self.said(.introduced, "Hi, I'm Tom")),
                "the reason is cut to one line")
            #expect(
                Self.height(SuggestedName(name: Self.long, reason: .soundsLike))
                    > Self.height(SuggestedName(name: "Cy", reason: .soundsLike)),
                "the name is cut to one line")
        }

        // ADR 0011 D402
        @Test func suggestionsInThePeopleLine() {
            let names = [
                "You", "Speaker 1", "Speaker 2", "Speaker 3", "Speaker 4", "Dee", "Them",
            ]
            let people = names.enumerated().map { index, name in
                MeetingConversation.Person(
                    voice: index == 0 ? .you : index == names.count - 1 ? .them : .speaker(UUID()),
                    name: name)
            }
            var suggestions: [UUID: SuggestedName] = [:]
            for (person, name) in zip(people[1...4], ["Cy", "Cy", Self.long, Self.accented]) {
                if case .speaker(let id) = person.voice {
                    suggestions[id] = SuggestedName(name: name, reason: .soundsLike)
                }
            }
            let line = MeetingPeopleLine(
                people: people, canRename: true, rename: { _, _ in }, suggestions: suggestions,
                accept: { _ in }
            )
            .font(Brand.Journal.meta)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.page)
            Snapshots.assertScreens(line, size: .width(Self.narrow), named: "peopleLineSuggestions")
        }

        // ADR 0011 D402
        @Test func twentyVoicesWithSuggestions() {
            let people =
                [MeetingConversation.Person(voice: .you, name: "You")]
                + (1...20).map {
                    MeetingConversation.Person(voice: .speaker(UUID()), name: "Speaker \($0)")
                }
            var suggestions: [UUID: SuggestedName] = [:]
            for (index, person) in people.enumerated() where index.isMultiple(of: 2) {
                if case .speaker(let id) = person.voice {
                    suggestions[id] = SuggestedName(
                        name: index == 10 ? Self.accented : "Person \(index)",
                        reason: .soundsLike)
                }
            }
            let line = MeetingPeopleLine(
                people: people, canRename: true, rename: { _, _ in }, suggestions: suggestions,
                accept: { _ in }
            )
            .font(Brand.Journal.meta)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.page)
            Snapshots.assertScreens(line, size: .width(Self.width), named: "twentyVoices")
        }

        static func said(
            _ kind: SpeakerClue.Kind, _ words: String, by speaker: String = "Lena",
            name: String = "Tom Becker"
        ) -> SuggestedName {
            SuggestedName(
                name: name,
                reason: .said(
                    SpeakerClue(name: name, kind: kind, line: 1, words: words), by: speaker))
        }

        // ADR 0011 D421
        @Test func renamePopoverWithTheReason() {
            Snapshots.assertScreens(
                Self.inARow(Self.popover(Self.said(.thanked, "Thanks, Tom"))),
                size: .width(Brand.Meetings.renameWidth), named: "renamePopoverReason")
        }

        // ADR 0011 D421
        @Test func aReasonForEachClue() {
            let long = "Maximiliana Theodora Castellanos-Wordsworth of the Platform Team"
            let suggested = [
                Self.said(.introduced, "Hi, I'm Tom"),
                Self.said(.asked, "Tom, can you go next", by: "You"),
                Self.said(.greeted, "Hi, Tom", by: "Speaker 2"),
                Self.said(.thanked, "Thanks, Tom"),
                Self.said(.last, "Thanks, Raj"),
                Self.said(
                    .asked,
                    "Maximiliana, could you tell everyone where the quarterly numbers for the pilot...",
                    by: Self.accented, name: long),
            ]
            let reasons = VStack(alignment: .leading, spacing: Brand.Spacing.lg) {
                ForEach(Array(suggested.enumerated()), id: \.offset) { _, suggested in
                    SuggestionReason(
                        suggestion: SpeakerSuggestion(
                            suggested: suggested, accept: {},
                            show: suggested.line == nil ? nil : {}),
                        speaker: "Speaker 3")
                }
            }
            .padding(Brand.Spacing.md)
            .frame(width: Brand.Meetings.renameWidth)
            .background(Color(nsColor: .windowBackgroundColor))
            Snapshots.assertScreens(
                reasons, size: .width(Brand.Meetings.renameWidth), named: "reasons")
        }

        // ADR 0011 D421
        @Test func aVoiceTheTalkPointsAtAsksInThePeopleLine() {
            let tom = UUID()
            let line = MeetingPeopleLine(
                people: [
                    MeetingConversation.Person(voice: .you, name: "You"),
                    MeetingConversation.Person(voice: .speaker(UUID()), name: "Lena"),
                    MeetingConversation.Person(voice: .speaker(tom), name: "Speaker 3"),
                    MeetingConversation.Person(voice: .speaker(UUID()), name: "Speaker 4"),
                ],
                canRename: true, rename: { _, _ in },
                suggestions: [tom: Self.said(.thanked, "Thanks, Tom")], accept: { _ in }
            )
            .font(Brand.Journal.meta)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(Brand.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.Color.page)
            Snapshots.assertScreens(line, size: .width(Self.width), named: "peopleLineAsks")
        }

        private static func popover(_ suggested: SuggestedName) -> SpeakerRenameView {
            SpeakerRenameView(
                name: "Speaker 3", lines: 6,
                suggestion: SpeakerSuggestion(suggested: suggested, accept: {}, show: {}),
                rename: { _ in }, cancel: {})
        }

        // ADR 0011 D402
        private static func inARow(_ popover: SpeakerRenameView) -> some View {
            popover
                .font(Brand.Meetings.speaker)
                .foregroundStyle(Brand.Color.listening)
                .lineLimit(1)
                .truncationMode(.tail)
                .background(Color(nsColor: .windowBackgroundColor))
        }

        private static func height(_ suggested: SuggestedName) -> CGFloat {
            Offscreen.host(
                inARow(popover(suggested)), size: .width(Brand.Meetings.renameWidth),
                appearance: .light
            ) { $0.frame.height }
        }

        private static let long =
            "Maximiliana Theodora Castellanos-Wordsworth of the Platform Reliability Team"
        private static let accented = "Zo\u{EB} \u{C5}ngstr\u{F6}m-\u{D8}vergaard"
        private static let width: CGFloat = 320
        private static let narrow: CGFloat = 260
    }
}
