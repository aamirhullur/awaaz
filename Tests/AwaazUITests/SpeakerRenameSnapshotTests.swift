import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D373
    @MainActor
    @Suite("Speaker rename snapshots")
    struct SpeakerRenameSnapshots {
        @Test func renamePopover() {
            Snapshots.captureScreens(
                SpeakerRenameView(name: "Speaker 3", lines: 2, rename: { _ in }, cancel: {})
                    .background(Color(nsColor: .windowBackgroundColor)),
                size: .width(Brand.Meetings.renameWidth), named: "renamePopover")
        }

        @Test func renamePopoverForThem() {
            Snapshots.captureScreens(
                SpeakerRenameView(
                    name: "Them", lines: 5, isEveryoneElse: true, rename: { _ in }, cancel: {}
                )
                .background(Color(nsColor: .windowBackgroundColor)),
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
                MeetingPeopleLine(people: people, canRename: true) { _, _ in }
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
            Snapshots.captureScreens(line, size: .width(Self.narrow), named: "longName")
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
            Snapshots.captureScreens(names, size: .width(Self.width), named: "renameName")
        }

        @Test func peopleLineWrapsBetweenNames() {
            let people = ["You", "Priya", "Speaker 3", "Speaker 4", "Natan Halvorsen", "Them"]
                .enumerated().map { index, name in
                    MeetingConversation.Person(
                        voice: index == 0 ? .you : .speaker(UUID()), name: name)
                }
            let line = MeetingPeopleLine(people: people, canRename: true) { _, _ in }
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textSecondary)
                .padding(Brand.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.Color.background)
            Snapshots.captureScreens(line, size: .width(Self.narrow), named: "peopleLineWraps")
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

        private static let width: CGFloat = 320
        private static let narrow: CGFloat = 260
    }
}
