import AwaazMeetings
import Foundation
import Observation

// ADR 0017 D63
@Observable
final class CalendarModel {
    // ADR 0017 D64
    enum Adding: Equatable {
        case steps
        case waiting
    }

    // ADR 0017 D61
    struct Week: Equatable {
        let next: NextCall
        let counts: [String: Int]
    }

    // ADR 0017 D61
    static let ahead: TimeInterval = 7 * 24 * 3600
    // ADR 0017 D63
    static let readAhead: TimeInterval = ahead + 24 * 3600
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
    @ObservationIgnored private var readUntil = Date.distantFuture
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

    // ADR 0017 D63
    func keepUp(with now: Date) {
        if now.addingTimeInterval(Self.ahead + EventMatch.lead + 60) > readUntil { readAgain() }
    }

    func read() async {
        BenchCount.hit("CalendarModel.read")
        // ADR 0017 D63
        guard await calendar.access() == .granted else {
            forget()
            return
        }
        let now = AppClock.now
        let end = now.addingTimeInterval(Self.readAhead)
        let accounts = await calendar.accounts()
        // ADR 0017 D60
        let events = await calendar.events(from: now, to: end, off: [])
        guard !Task.isCancelled else { return }
        readUntil = end
        // ADR 0017 D64
        let listed = Set(accounts.map(\.id))
        if !arrived.isSubset(of: listed) { arrived.formIntersection(listed) }
        let new = listed.subtracting(self.accounts.map(\.id))
        if hasRead, !new.isEmpty {
            arrived = new
            adding = nil
        }
        if accounts != self.accounts { self.accounts = accounts }
        if events != self.events { self.events = events }
    }

    // ADR 0017 D63
    func forget() {
        accounts = []
        events = nil
        arrived = []
    }

    private func leave() {
        ask = nil
        adding = nil
        arrived = []
    }

    // ADR 0017 D61
    func week(at now: Date, off: Set<String>) -> Week? {
        BenchCount.hit("CalendarModel.week")
        guard let events else { return nil }
        let end = now.addingTimeInterval(Self.ahead)
        let listed = accounts.flatMap(\.calendars).map(\.id)
        var counts: [String: Int] = [:]
        for id in listed {
            let own = events.filter { $0.calendarID == id }
            counts[id] = EventMatch.ahead(from: now, until: end, among: own).count
        }
        let on = events.filter { !$0.isOff(off) }
        let next: NextCall =
            if let first = NextCall.first(from: now, until: end, among: on) {
                first
            } else if off.isSuperset(of: listed) {
                .everyCalendarOff
            } else if off.contains(where: { counts[$0, default: 0] > 0 }) {
                .onlyInCalendarsOff
            } else {
                .nothingAhead
            }
        return Week(next: next, counts: counts)
    }

    // ADR 0017 D64
    var isWaiting: Bool { adding == .waiting }

    func addAccount() {
        adding = .steps
    }

    func stopAdding() {
        adding = nil
    }

    // ADR 0017 D64
    func openAccounts() {
        adding = .waiting
        open(Self.accountsSettings)
    }

    func openPrivacy() {
        open(Self.privacySettings)
    }
}
