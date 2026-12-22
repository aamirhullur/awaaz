import AwaazCore
import AwaazMeetings
import AwaazStore
import Foundation
import SwiftUI
import Synchronization

// ADR 0013 D29
@MainActor
enum TryDay {
    private static let mail = E2EFixture.mail
    private static let notes = E2EFixture.notes
    private static let messages = E2EFixture.messages
    private static let textEdit = E2EFixture.textEdit

    static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let calendar = AppClock.calendar
        let midnight = calendar.startOfDay(for: AppClock.now)
        let start = calendar.date(byAdding: .day, value: day, to: midnight) ?? midnight
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
    }

    static func seed(into store: TakeStore) throws {
        for (number, take) in takes.enumerated() {
            let landed =
                take.landed
                ? Receipt(
                    appName: take.app.name, bundleID: take.app.bundleID, text: take.text,
                    insertedAt: take.at) : nil
            let seconds = max(take.text.split(separator: " ").count / 2, 3)
            try store.save(
                TakeRecord(
                    id: UUID(uuidString: String(format: "E2E00000-0000-4000-8100-%012d", number))!,
                    startedAt: take.at, durationMs: seconds * 1000, rawText: take.text,
                    finalText: take.text, mode: .dictate, appBundleID: take.app.bundleID,
                    appName: take.app.name, windowTitle: nil, receipt: landed,
                    levels: levels(seconds: seconds, seed: number)),
                audioData: nil)
        }
        for meeting in meetings { try store.restore(meeting) }
    }

    private static func levels(seconds: Int, seed: Int) -> [UInt8] {
        (0..<(seconds * 1000 / 80)).map { index in
            let slow = sin(Double(index) * 0.21 + Double(seed)) * 0.5 + 0.5
            let quick = sin(Double(index) * 0.83 + Double(seed) * 2.1) * 0.5 + 0.5
            return UInt8(50 + 180 * (0.6 * slow + 0.4 * quick))
        }
    }

    private struct Take {
        let at: Date
        let app: E2EFixture.App
        let text: String
        var landed = true
    }

    private static var takes: [Take] {
        [
            Take(
                at: at(-1, 9, 4), app: notes,
                text: "Ask Joan which stations still send paper tables."),
            Take(
                at: at(-1, 9, 41), app: mail,
                text: "Hi Marta, could you send me the paper sizes your press can take?"),
            Take(
                at: at(-1, 9, 44), app: mail,
                text: "We are thinking of a folded map, about as big as a hand when it is closed."),
            Take(
                at: at(-1, 11, 20), app: messages,
                text: "Yes, the blue one. The green looks like land."),
            Take(
                at: at(-1, 13, 15), app: notes,
                text: "The low water line should be drawn lighter than the coast."),
            Take(
                at: at(-1, 15, 2), app: mail,
                text: "I will check the two harbour names with the port office."),
            Take(
                at: at(-1, 16, 26), app: messages,
                text: "Good idea, let us try it on the small map first."),
            Take(
                at: at(0, 8, 52), app: notes,
                text: "Remember to water the ferns before the weekend."),
            Take(
                at: at(0, 9, 6), app: mail,
                text:
                    "Morning Joan, the tide data for March came in last night and it looks complete."
            ),
            Take(
                at: at(0, 9, 8), app: mail,
                text:
                    "Two stations are missing their low water times, so I have asked for them again."
            ),
            Take(
                at: at(0, 9, 11), app: mail,
                text: "I will send you the cleaned file tomorrow morning."),
            Take(
                at: at(0, 9, 32), app: messages,
                text: "Running five minutes late, start without me."),
            Take(
                at: at(0, 10, 31), app: notes,
                text:
                    "Three things for the release: the new icons, the store text, the privacy page."
            ),
            Take(
                at: at(0, 10, 47), app: mail,
                text: "Thanks for the notes, Marta. I will send the draft over by Friday afternoon."
            ),
            Take(at: at(0, 11, 5), app: messages, text: "The map loads twice as fast now."),
            Take(
                at: at(0, 11, 7), app: messages,
                text: "Try it on the old laptop and tell me if the fans start."),
            Take(at: at(0, 11, 12), app: messages, text: "Perfect, then we keep it."),
            Take(
                at: at(0, 11, 48), app: textEdit,
                text: "Every tide table is checked against two stations before it goes in.",
                landed: false),
            Take(
                at: at(0, 14, 5), app: notes,
                text: "Marta says the matte paper folds better but costs a little more."),
            Take(
                at: at(0, 15, 31), app: mail,
                text: "Hi both, here is what we agreed on this afternoon."),
            Take(
                at: at(0, 15, 34), app: mail,
                text:
                    "The beta goes out on the twentieth, and the installer gets signed before that."
            ),
            Take(
                at: at(0, 15, 38), app: mail,
                text: "If anything looks off, tell me before Thursday."),
            Take(
                at: at(0, 16, 20), app: messages, text: "On my way to the desk, two minutes."),
            Take(
                at: at(0, 16, 41), app: mail,
                text: "Could we move the paper test to Thursday morning instead?"),
        ]
    }

    private static let voice: [Float] = (0..<256).map { $0 == 0 ? 1 : 0 }
    // ADR 0011 D402
    private static let nearVoice: [Float] = (0..<256).map { $0 == 0 ? 0.6 : $0 == 1 ? 0.8 : 0 }
    static let tom = Voiceprint(name: "Tom", embedding: voice, speech: 600)

    private struct Call {
        let number: Int
        let start: Date
        let end: Date
        let title: String
        let people: [String?]
        let turns: [(minute: Double, person: Int, text: String)]
    }

    private static var meetings: [StoredMeeting] {
        var line: Int64 = 0
        return calls.map { call in
            func id(_ person: Int) -> UUID {
                UUID(
                    uuidString: String(
                        format: "E2E00000-0000-4000-9200-%012d", call.number * 10 + person))!
            }
            let you = MeetingSpeakerRecord(id: id(0), label: 1, name: "You", nameSource: .you)
            let others = call.people.enumerated().map { index, name in
                MeetingSpeakerRecord(
                    id: id(index + 1), label: index + 2, name: name,
                    nameSource: name == nil ? nil : .meet, voice: name == nil ? nearVoice : nil,
                    speech: name == nil ? 300 : nil)
            }
            let lines = call.turns.map { turn in
                line += 1
                return MeetingLineRecord(
                    id: line, track: turn.person == 0 ? .you : .call, speakerID: id(turn.person),
                    start: turn.minute * 60,
                    end: turn.minute * 60 + Double(turn.text.split(separator: " ").count) * 4,
                    heard: turn.text, text: turn.text)
            }
            return StoredMeeting(
                meeting: MeetingRecord(
                    id: UUID(
                        uuidString: String(format: "E2E00000-0000-4000-9000-%012d", call.number))!,
                    startedAt: call.start, endedAt: call.end, title: call.title,
                    appBundleID: E2EFixture.safari.bundleID, appName: E2EFixture.safari.name,
                    state: .ready, locale: "en_US"),
                speakers: [you] + others, lines: lines, names: [], marks: [])
        }
    }

    private static var calls: [Call] {
        [
            Call(
                number: 11, start: at(-1, 10, 15), end: at(-1, 10, 50), title: "Harbour names",
                people: ["Joan"],
                turns: [
                    (0.2, 0, "Shall we go through the list from the top?"),
                    (2.1, 1, "Yes. The first twenty are fine, it starts to get odd after that."),
                    (6.5, 0, "Odd how?"),
                    (
                        7.2, 1,
                        "Two harbours changed their names and the old maps still use the old ones."
                    ),
                    (13, 0, "Then we print the new name and put the old one in brackets."),
                    (22, 1, "I can send you the full list tonight."),
                    (28, 0, "Great. Do we need the port office to confirm it?"),
                    (30, 1, "Let me look at how they did it last year."),
                ]),
            Call(
                number: 12, start: at(0, 9, 40), end: at(0, 10, 10), title: "Morning check-in",
                people: ["Priya", "Joan"],
                turns: [
                    (0.3, 1, "Morning. Who wants to start?"),
                    (1, 2, "I can. The March tables are in, two stations are late."),
                    (4.2, 0, "I wrote to them this morning."),
                    (6, 2, "Good, then I start on April today."),
                    (
                        9.5, 1,
                        "The map is faster, but the first load still stutters on old machines."
                    ),
                    (13.1, 0, "How old?"),
                    (13.9, 1, "Eight years or so."),
                    (
                        17, 0,
                        "Let us support old laptops too. People keep one on the boat for years."
                    ),
                    (21.4, 1, "Then I look at it before lunch."),
                    (26, 2, "That is all from me."),
                ]),
            Call(
                number: 13, start: at(0, 13, 0), end: at(0, 13, 50),
                title: "Marta Ellery, printing", people: ["Marta"],
                turns: [
                    (0.4, 1, "I have three papers here, can you see them?"),
                    (1.4, 0, "Yes. Is the middle one matte?"),
                    (3, 1, "Matte, and it folds best. It costs a little more."),
                    (9, 0, "How much more for two thousand copies?"),
                    (10.2, 1, "I would have to work that out. I can send you the price tomorrow."),
                    (18, 0, "Then let us go with matte unless the price is silly."),
                    (25, 1, "And the fold, eight panels or ten?"),
                    (27, 0, "Eight panels. Ten gets too thick for a pocket."),
                    (36, 1, "Fine by me. Will the coast line be black or dark blue?"),
                    (40, 0, "Let me look at both on paper first."),
                ]),
            Call(
                number: 14, start: at(0, 14, 30), end: at(0, 15, 15), title: "Release planning",
                people: ["Priya", nil],
                turns: [
                    (0.07, 0, "Hi both, can you hear me all right?"),
                    (0.7, 1, "Loud and clear. Shall we start with the date?"),
                    (
                        1.5, 0,
                        "Yes. I think we can ship the beta on the twentieth. The installer still needs signing, though."
                    ),
                    (3.4, 2, "I can take the signing work this week."),
                    (4.6, 2, "It needs one new certificate, and that takes a day or two."),
                    (5.9, 1, "Thanks, Tom. Then the beta goes out on the twentieth."),
                    (8.2, 0, "Good. What about the help page?"),
                    (9, 1, "The text is there, the pictures are still the old ones."),
                    (11.5, 2, "I would not hold the beta for pictures."),
                    (13, 0, "Agreed. New pictures come with the full release."),
                    (16.2, 1, "Who tells support about the new help page?"),
                    (17.4, 2, "Is it the same people as last time?"),
                    (18.6, 1, "I think so, but I am not sure."),
                    (22, 0, "Let us go through the list of bugs. There are nine left."),
                    (23.2, 2, "Four of those are only on old machines."),
                    (25, 1, "We said this morning that we support those."),
                    (26.8, 0, "We did, so they stay in."),
                    (30.1, 2, "Then I need until Monday for the last two."),
                    (32.4, 1, "Monday is fine if the rest is in by Friday."),
                    (35, 0, "Can we show it to five people outside before that?"),
                    (36.3, 1, "I know a sailing club that would love to try it."),
                    (37.5, 1, "I will ask the club tonight."),
                    (40.2, 2, "Should we send the notes to the whole team?"),
                    (41.1, 0, "Yes, I will write up the notes after this call."),
                    (43.4, 1, "Great. See you both at five."),
                ]),
        ]
    }

    nonisolated final class Planned: MeetingCalendar {
        private let events: [CalendarEvent]
        private let answer: Mutex<CalendarAccess>

        init(events: [CalendarEvent], access: CalendarAccess) {
            self.events = events
            answer = Mutex(access)
        }

        func access() async -> CalendarAccess { answer.withLock { $0 } }

        func requestAccess() async -> CalendarAccess {
            answer.withLock { access in
                if access == .undecided { access = .granted }
                return access
            }
        }

        func accounts() async -> [CalendarAccount] {
            guard answer.withLock({ $0 }) == .granted else { return [] }
            return [
                CalendarAccount(
                    id: "work", name: "Harbour Maps", kind: .other,
                    calendars: [
                        .init(id: "own", name: "Sam", color: .blue),
                        .init(id: "team", name: "Team", color: .green),
                    ]),
                CalendarAccount(
                    id: "icloud", name: "iCloud", kind: .iCloud,
                    calendars: [.init(id: "home", name: "Home", color: .orange)]),
            ]
        }

        func changes() -> AsyncStream<Void> {
            AsyncStream { changes in
                changes.yield()
                changes.finish()
            }
        }

        func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] {
            guard answer.withLock({ $0 }) == .granted else { return [] }
            return events.filter {
                $0.start >= start && $0.start < end && !off.contains($0.calendarID ?? "")
            }
        }
    }

    static var calendar: Planned {
        func event(
            _ start: Date, minutes: Int, _ title: String, _ names: [String],
            on calendar: String = "own"
        ) -> CalendarEvent {
            CalendarEvent(
                title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                origin: .init(isDefault: true),
                attendees: [.init(name: "Sam", email: nil, isYou: true)]
                    + names.map { .init(name: $0, email: nil) }, calendarID: calendar)
        }
        return Planned(
            events: [
                event(at(0, 17, 0), minutes: 30, "Design review", ["Priya", "Tom"]),
                event(at(0, 18, 15), minutes: 30, "Paper samples", ["Marta"]),
                event(
                    at(1, 9, 40), minutes: 20, "Morning check-in", ["Priya", "Joan"], on: "team"),
                event(at(1, 11, 0), minutes: 60, "Tide tables, April", ["Joan"]),
                event(
                    at(2, 9, 40), minutes: 20, "Morning check-in", ["Priya", "Joan"], on: "team"),
                event(at(2, 10, 30), minutes: 45, "Paper test", ["Marta"]),
                event(at(2, 15, 0), minutes: 30, "Sailing club", ["Priya"], on: "home"),
                event(
                    at(3, 9, 40), minutes: 20, "Morning check-in", ["Priya", "Joan"], on: "team"),
                event(at(3, 14, 0), minutes: 45, "Harbour names", ["Joan"]),
            ], access: MeetingFixture.calendarAccess() ?? .granted)
    }
}
