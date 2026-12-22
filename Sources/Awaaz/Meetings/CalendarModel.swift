import AwaazMeetings
import Foundation
import Observation

// ADR 0017 D63
@Observable
final class CalendarModel {
    // ADR 0017 D64
    enum Adding: Equatable {
        case steps
        case waiting(besides: Set<String>)
    }

    // ADR 0017 D61
    struct Week: Equatable {
        let next: NextCall
        let counts: [String: Int]
    }

    // ADR 0017 D61
    static let ahead: TimeInterval = 7 * 24 * 3600
    // ADR 0017 D65
    static let accountsSettings = URL(
        string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!
    static let privacySettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!

    private(set) var accounts: [CalendarAccount] = []
    // ADR 0017 D64
    private(set) var adding: Adding?
    private(set) var arrived: Set<String> = []
    private var events: [CalendarEvent]?
    @ObservationIgnored private let calendar: any MeetingCalendar
    @ObservationIgnored private let open: (URL) -> Void
    @ObservationIgnored private var ask: AsyncStream<Void>.Continuation?
    @ObservationIgnored private var follows = 0

    init(calendar: any MeetingCalendar, open: @escaping (URL) -> Void) {
        self.calendar = calendar
        self.open = open
    }

    func follow() async {
        let (asks, ask) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.ask = ask
        follows += 1
        let turn = follows
        let changes = Task { [calendar] in
            for await _ in calendar.changes() { ask.yield() }
        }
        defer {
            changes.cancel()
            if turn == follows { leave() }
        }
        for await _ in asks { await read() }
    }

    var hasRead: Bool { events != nil }

    func readAgain() {
        ask?.yield()
    }

    func read() async {
        let now = AppClock.now
        let accounts = await calendar.accounts()
        // ADR 0017 D60
        let events = await calendar.events(
            from: now, to: now.addingTimeInterval(Self.ahead + EventMatch.lead + 60), off: [])
        guard !Task.isCancelled else { return }
        // ADR 0017 D64
        if case .waiting(let known) = adding {
            let new = Set(accounts.map(\.id)).subtracting(known)
            if !new.isEmpty {
                arrived = new
                adding = nil
            }
        }
        if accounts != self.accounts { self.accounts = accounts }
        if events != self.events { self.events = events }
    }

    private func leave() {
        ask = nil
        adding = nil
        arrived = []
    }

    // ADR 0017 D61
    func week(at now: Date, off: Set<String>) -> Week? {
        guard let events else { return nil }
        let end = now.addingTimeInterval(Self.ahead)
        func meetings(off: Set<String>) -> [CalendarEvent] {
            EventMatch.meetings(
                from: now, until: end,
                among: events.filter { event in
                    event.calendarID.map { !off.contains($0) } ?? true
                })
        }
        let named = meetings(off: off)
        let listed = accounts.flatMap(\.calendars).map(\.id)
        var counts: [String: Int] = [:]
        for id in listed {
            let own = off.contains(id) ? meetings(off: off.subtracting([id])) : named
            counts[id] = own.count(where: { $0.calendarID == id })
        }
        let next: NextCall =
            named.first.map { NextCall.meeting(NextCall.Meeting($0)) }
            ?? (off.isSuperset(of: listed) ? .everyCalendarOff : .nothingAhead)
        return Week(next: next, counts: counts)
    }

    // ADR 0017 D64
    var isWaiting: Bool {
        guard case .waiting = adding else { return false }
        return true
    }

    func addAccount() {
        adding = .steps
    }

    func stopAdding() {
        adding = nil
    }

    // ADR 0017 D64
    func openAccounts() {
        if !isWaiting { adding = .waiting(besides: Set(accounts.map(\.id))) }
        open(Self.accountsSettings)
    }

    func openPrivacy() {
        open(Self.privacySettings)
    }
}
