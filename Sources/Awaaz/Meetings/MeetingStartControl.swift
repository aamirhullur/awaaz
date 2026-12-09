import Foundation

// ADR 0011 D398
struct MeetingStartControl: Equatable {
    enum Press: Equatable {
        case record(CallApp)
        case recordByHand(ManualStart)
        case stop
    }

    let title: String
    let press: Press?
    let line: String
    let failed: Bool
    let opensMicrophoneSettings: Bool

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], byHand: ManualStart,
        failure: MeetingCoordinator.StartFailure?, minute: Int
    ) {
        failed = phase == .idle && failure != nil
        opensMicrophoneSettings = phase == .idle && failure == .microphone
        switch phase {
        case .idle:
            if let found = Self.found(callApps, byHand: byHand) {
                title = MeetingMenu.recordTitle(found)
                press = .record(found)
                line = failure?.message ?? "Records \(found.name) and your microphone"
            } else {
                title = MeetingMenu.recordTitle(byHand)
                press = .recordByHand(byHand)
                line = failure?.message ?? Self.records(byHand)
            }
        case .starting(let appName):
            title = "Starting..."
            press = nil
            line = appName.map { "Starting to record \($0)" } ?? "Starting to record"
        case .recording(let recording):
            title = MeetingMenu.stopTitle
            press = .stop
            line = "Recording \(recording.callName)" + (minute > 0 ? ", \(minute) min" : "")
        case .stopping(let recording), .sorting(let recording):
            title = "Finishing..."
            press = nil
            line = "Finishing \(recording.callName)"
        }
    }

    private static func found(_ callApps: [CallApp], byHand: ManualStart) -> CallApp? {
        if case .app(let front) = byHand,
            let match = callApps.first(where: { $0.bundleID == front.bundleID })
        {
            return match
        }
        return callApps.first
    }

    private static func records(_ start: ManualStart) -> String {
        switch start {
        case .app(let app): "Records \(app.name) and your microphone"
        case .everyApp: "Records all sound on this Mac and your microphone"
        }
    }
}
