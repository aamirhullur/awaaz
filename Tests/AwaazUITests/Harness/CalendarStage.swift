import AwaazMeetings
import Foundation
import SwiftUI

@testable import Awaaz

// ADR 0017 D62
@MainActor
enum CalendarStage: String, CaseIterable {
    case neverAsked
    case refused
    case addOnly
    case allowed
    case onlyICloud
    case adding
    case waiting
    case noEvents
    case overlapping
    case everyOff
    case onlyInOff
    case crowded

    static let google = CalendarAccount(
        id: "google", name: "Google", kind: .other,
        calendars: [
            listed("work", "Work", 0x3F6BA8), listed("design", "Design team", 0x7D5BA6),
        ])
    static let iCloud = CalendarAccount(
        id: "icloud", name: "iCloud", kind: .iCloud,
        calendars: [listed("home", "Home", 0x2C8A5B)])
    static let crowd = CalendarAccount(
        id: "crowd", name: "nora.lindqvist.and.everyone.at.home@mailbox.example", kind: .other,
        calendars: [
            listed("work", "Work", 0x3F6BA8), listed("work2", "Work", 0xC97B2A),
            listed("cafe", "Caf\u{E9} Zo\u{EB} \u{C5}ngstr\u{F6}m", 0x9A5B3C),
            listed(
                "quarter",
                "Quarterly planning with the whole design, research and support team", 0x7D5BA6),
        ] + (1...9).map { listed("room\($0)", "Project room \($0)", 0x2C8A8A) })

    static func listed(_ id: String, _ name: String, _ hex: UInt32) -> CalendarAccount.Listed {
        CalendarAccount.Listed(id: id, name: name, color: Color(nsColor: Brand.Color.srgb(hex)))
    }

    static func event(
        _ title: String, inHours hours: Double, on calendarID: String,
        with people: [String] = ["Tom Okafor"]
    ) -> CalendarEvent {
        let start = UIWorld.now.addingTimeInterval(hours * 3600)
        let you = CalendarEvent.Attendee(name: "Rowan Fairley", email: nil, isYou: true)
        return CalendarEvent(
            title: title, start: start, end: start.addingTimeInterval(1800), origin: .own,
            url: URL(string: "https://meet.google.com/abc-defg-hij"),
            attendees: [you] + people.map { CalendarEvent.Attendee(name: $0, email: nil) },
            calendarID: calendarID)
    }

    static var week: [CalendarEvent] {
        [
            event(
                "Roadmap review", inHours: 25.0 / 60, on: "work",
                with: ["Nora Lindqvist", "Tom Okafor", "Lena Brandt"]),
            event(
                "Design critique", inHours: 21.5, on: "design",
                with: ["Nora Lindqvist", "Sam Reyes"]),
            event("Kitchen plans", inHours: 88.5, on: "home", with: ["Nadia Frost"]),
        ]
            + [15.5, 17, 39.5, 41, 63.5].map { event("Standup", inHours: $0, on: "work") }
            + [45.5, 69.5].map { event("Design critique", inHours: $0, on: "design") }
    }

    var calendar: CountingCalendar {
        switch self {
        case .neverAsked:
            CountingCalendar(access: .undecided)
        case .refused:
            CountingCalendar(access: .denied)
        case .addOnly:
            CountingCalendar(access: .addOnly)
        case .allowed, .everyOff:
            CountingCalendar(
                access: .granted, accounts: [Self.google, Self.iCloud], events: Self.week)
        case .onlyInOff:
            CountingCalendar(
                access: .granted, accounts: [Self.google, Self.iCloud],
                events: Self.week.filter { $0.calendarID == "work" })
        case .noEvents:
            CountingCalendar(access: .granted, accounts: [Self.google, Self.iCloud])
        case .overlapping:
            CountingCalendar(
                access: .granted, accounts: [Self.google, Self.iCloud],
                events: [
                    Self.event("Roadmap review", inHours: 1.5, on: "work"),
                    Self.event("Design critique", inHours: 1.5, on: "design"),
                ])
        case .onlyICloud, .adding, .waiting:
            CountingCalendar(access: .granted, accounts: [Self.iCloud], events: Self.week)
        case .crowded:
            CountingCalendar(
                access: .granted, accounts: [Self.crowd, Self.iCloud],
                events: [
                    Self.event(
                        "Roadmap review for the spring release with every team that ships in it",
                        inHours: 1.5, on: "quarter",
                        with: [
                            "Maximiliana Featherstonehaugh-Lindqvist",
                            "Bartholomew Okonkwo-Castellanos", "Tom Okafor", "Lena Brandt",
                            "Sam Reyes", "Nadia Frost", "Wren Halloway",
                        ]),
                    Self.event("Kitchen plans", inHours: 88.5, on: "home"),
                ])
        }
    }

    var off: Set<String> {
        switch self {
        case .everyOff: ["work", "design", "home"]
        case .onlyInOff: ["work"]
        case .crowded: ["work2"]
        default: []
        }
    }

    var sizes: [Snapshots.WindowSize] {
        self == .allowed || self == .crowded ? Snapshots.WindowSize.allCases : [.standard]
    }

    func prepare(_ model: CalendarModel) {
        guard self == .adding || self == .waiting else { return }
        model.addAccount()
        if self == .waiting { model.openAccounts() }
    }
}
