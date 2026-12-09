import Foundation

// ADR 0011 D398
struct MeetingStartControl: Equatable {
    enum Press: Equatable {
        case record(CallApp)
        case recordByHand(ManualStart)
        case stop

        var source: MeetingCoordinator.Source? {
            switch self {
            case .record(let app): .found(app: app.bundleID, name: app.name)
            case .recordByHand(let start): start.source
            case .stop: nil
            }
        }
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
            let start = Self.start(byHand)
            if let found = Self.found(callApps, byHand: byHand) {
                main = Start(
                    title: "Record \(found.title)", press: .record(found),
                    hint: Self.records(found.name))
                self.byHand = byHand.duplicates(callApps) ? nil : start
                line = Self.records(found.name)
            } else {
                main = start
                self.byHand = nil
                line = Self.records(byHand)
            }
        case .starting(let appName):
            main = Start(title: "Starting...", press: nil, hint: nil)
            self.byHand = nil
            line = appName.map { "Starting to record \($0)" } ?? "Starting to record"
        case .recording(let recording):
            main = Start(
                title: MeetingMenu.stopTitle, press: .stop,
                hint: "Stops recording and saves the meeting")
            self.byHand = nil
            line = "Recording \(recording.callName)" + (minute > 0 ? ", \(minute) min" : "")
        case .stopping(let recording), .sorting(let recording):
            main = Start(title: "Finishing...", press: nil, hint: nil)
            self.byHand = nil
            line = "Finishing \(recording.callName)"
        }
        guard let shown else { return }
        if let byHand = self.byHand, byHand.press?.source == shown.source {
            self.byHand?.failure = shown.failure.message
        } else {
            main.failure = shown.failure.message
        }
    }

    private static func start(_ byHand: ManualStart) -> Start {
        Start(
            title: MeetingMenu.recordTitle(byHand), press: .recordByHand(byHand),
            hint: records(byHand))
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
        case .app(let app): records(app.name)
        case .everyApp: "Records all sound on this Mac and your microphone"
        }
    }

    private static func records(_ name: String) -> String {
        "Records \(name) and your microphone"
    }
}
