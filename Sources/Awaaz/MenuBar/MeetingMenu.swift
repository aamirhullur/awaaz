import Foundation

// ADR 0011 D359
struct MeetingMenu: Equatable {
    enum Item: Equatable {
        case line(String)
        case record(CallApp)
        // ADR 0017 D50
        case recordByHand(ManualStart)
        // ADR 0017 D46
        case audioSettings
        // ADR 0017 D52
        case microphoneSettings
        case stop
        case useCalendar
    }

    let items: [Item]

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], byHand: ManualStart = .everyApp,
        failure: MeetingCoordinator.StartFailure?, calendar: CalendarAccess, hasMeetings: Bool,
        now: Date, title: String? = nil, callUnheard: Bool = false
    ) {
        let call: [Item]
        switch phase {
        case .idle:
            // ADR 0017 D52
            let failed: [Item] =
                failure.map {
                    [.line($0.message)] + ($0 == .microphone ? [.microphoneSettings] : [])
                }
                ?? []
            // ADR 0017 D50
            let started: [Item] = byHand.duplicates(callApps) ? [] : [.recordByHand(byHand)]
            call = failed + callApps.map(Item.record) + started
        case .starting(let appName):
            call = [.line(appName.map { "Starting to record \($0)" } ?? "Starting to record")]
        case .recording(let recording):
            let elapsed = Self.elapsed(now.timeIntervalSince(recording.startedAt))
            call =
                [.line("Recording \(Self.name(title, recording)), \(elapsed)")]
                + (callUnheard ? [.line(Self.unheardLine), .audioSettings] : []) + [.stop]
        case .stopping(let recording), .sorting(let recording):
            call = [.line("Finishing \(Self.name(title, recording))")]
        }
        // ADR 0011 D383
        let records = phase != .idle || !callApps.isEmpty || hasMeetings
        items = call + (calendar == .undecided && records ? [.useCalendar] : [])
    }

    // ADR 0011 D423
    private static func name(
        _ title: String?, _ recording: MeetingCoordinator.Recording
    ) -> String {
        title.map { LastTakeSummary.firstLine(of: $0, fits: LastTakeSummary.fitsTheMenu) }
            ?? recording.callName
    }

    static func recordTitle(_ app: CallApp) -> String {
        "Record \(app.title)"
    }

    // ADR 0017 D50
    static func recordTitle(_ start: ManualStart) -> String {
        switch start {
        case .app(let app): "Record Meeting in \(app.name)"
        case .everyApp: "Record Meeting, All Sound"
        }
    }

    static let stopTitle = "Stop Recording"

    static let unheardLine = "Awaaz can't hear the call."

    static let audioSettingsTitle = "Turn On System Audio Recording..."

    // ADR 0017 D52
    static let microphoneSettingsTitle = "Turn On Microphone Access..."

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
