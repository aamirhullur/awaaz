import Foundation

// ADR 0011 D359
struct MeetingMenu: Equatable {
    enum Item: Equatable {
        case line(String)
        case record(CallApp)
        case stop
        case useCalendar
    }

    let items: [Item]

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], failure: String?,
        calendar: CalendarAccess, hasMeetings: Bool, now: Date
    ) {
        let call: [Item]
        switch phase {
        case .idle:
            call = (failure.map { [.line($0)] } ?? []) + callApps.map(Item.record)
        case .starting(let appName):
            call = [.line("Starting to record \(appName)")]
        case .recording(let recording):
            let elapsed = Self.elapsed(now.timeIntervalSince(recording.startedAt))
            call = [.line("Recording \(recording.appName) call, \(elapsed)"), .stop]
        case .stopping(let recording), .sorting(let recording):
            call = [.line("Finishing \(recording.appName) call")]
        }
        // ADR 0011 D383
        let records = phase != .idle || !callApps.isEmpty || hasMeetings
        items = call + (calendar == .undecided && records ? [.useCalendar] : [])
    }

    static func recordTitle(_ app: CallApp) -> String {
        "Record \(app.name) Call"
    }

    static let stopTitle = "Stop Recording"

    static let calendarTitle = "Name Meetings from Calendar..."

    static func elapsed(_ seconds: TimeInterval) -> String {
        let whole = max(Int(seconds), 0)
        let hours = whole / 3600
        let minutes = whole / 60 % 60
        let rest = whole % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }
}
