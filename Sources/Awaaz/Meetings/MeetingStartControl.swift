import Foundation

// ADR 0011 D398
struct MeetingStartControl: Equatable {
    enum Press: Equatable {
        case record(CallApp)
        case recordByHand(ManualStart)
        case stop
    }

    struct Start: Equatable {
        let title: String
        let press: Press?
        let hint: String?
        // ADR 0017 D52
        var failure: String? = nil
    }

    private(set) var main: Start
    // ADR 0017 D50
    private(set) var byHand: Start?
    let line: String
    let opensMicrophoneSettings: Bool

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], byHand: ManualStart,
        failed: MeetingCoordinator.Failed?, minute: Int
    ) {
        let shown = phase == .idle ? failed : nil
        opensMicrophoneSettings = shown?.failure == .microphone
        switch phase {
        case .idle:
            let start = Start(
                title: MeetingMenu.recordTitle(byHand), press: .recordByHand(byHand),
                hint: Self.records(byHand))
            let inFront = callApps.first { byHand.duplicates([$0]) }
            if let found = inFront ?? callApps.first {
                line = Self.records(found.name)
                main = Start(title: "Record \(found.title)", press: .record(found), hint: line)
                self.byHand = inFront == nil ? start : nil
            } else {
                line = Self.records(byHand)
                main = start
            }
        case .starting(let appName):
            main = Start(title: "Starting...", press: nil, hint: nil)
            line = appName.map { "Starting to record \($0)" } ?? "Starting to record"
        case .recording(let recording):
            main = Start(
                title: MeetingMenu.stopTitle, press: .stop,
                hint: "Stops recording and saves the meeting")
            line = "Recording \(recording.callName)" + (minute > 0 ? ", \(minute) min" : "")
        case .stopping(let recording), .sorting(let recording):
            main = Start(title: "Finishing...", press: nil, hint: nil)
            line = "Finishing \(recording.callName)"
        }
        guard let shown else { return }
        let isByHand: Bool = if case .found = shown.source { false } else { self.byHand != nil }
        if isByHand {
            self.byHand?.failure = shown.failure.message
        } else {
            main.failure = shown.failure.message
        }
    }

    private static func records(_ start: ManualStart) -> String {
        switch start {
        case .app(let app): records(app.name)
        case .everyApp: "Records all sound on this Mac and your microphone"
        }
    }

    private static func records(_ name: String) -> String {
        "Records \(name) and your microphone"
    }
}
