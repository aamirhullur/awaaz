import Foundation

// ADR 0011 D359
struct MeetingMenu: Equatable {
    enum Item: Equatable {
        case line(String)
        case record(CallApp)
        // ADR 0017 D25
        case audioSettings
        case stop
    }

    let items: [Item]

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], failure: String?, now: Date,
        callUnheard: Bool = false
    ) {
        switch phase {
        case .idle:
            items = (failure.map { [.line($0)] } ?? []) + callApps.map(Item.record)
        case .starting(let appName):
            items = [.line("Starting to record \(appName)")]
        case .recording(let recording):
            let elapsed = Self.elapsed(now.timeIntervalSince(recording.startedAt))
            items =
                [.line("Recording \(recording.appName) call, \(elapsed)")]
                + (callUnheard ? [.line(Self.unheardLine), .audioSettings] : []) + [.stop]
        case .stopping(let recording), .sorting(let recording):
            items = [.line("Finishing \(recording.appName) call")]
        }
    }

    static func recordTitle(_ app: CallApp) -> String {
        "Record \(app.name) Call"
    }

    static let stopTitle = "Stop Recording"
    static let unheardLine = "Awaaz can't hear the call."
    static let audioSettingsTitle = "Turn On System Audio Recording..."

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
