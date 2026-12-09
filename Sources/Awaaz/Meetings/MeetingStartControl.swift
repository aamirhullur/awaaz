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
    }

    let main: Start
    // ADR 0017 D50
    let byHand: Start?
    let line: String
    let failure: String?
    let opensMicrophoneSettings: Bool

    init(
        phase: MeetingCoordinator.Phase, callApps: [CallApp], byHand: ManualStart,
        failure: MeetingCoordinator.StartFailure?, minute: Int
    ) {
        self.failure = phase == .idle ? failure?.message : nil
        opensMicrophoneSettings = phase == .idle && failure == .microphone
        switch phase {
        case .idle:
            let start = Self.start(byHand)
            if let found = Self.found(callApps, byHand: byHand) {
                main = Start(
                    title: "Record \(Self.short(found.title))", press: .record(found),
                    hint: Self.records(found.name))
                self.byHand = byHand.duplicates(callApps) ? nil : start
                line = Self.records(Self.short(found.name))
            } else {
                main = start
                self.byHand = nil
                line = Self.records(byHand, short: true)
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
    }

    static let longestName = 24

    static func short(_ name: String) -> String {
        guard name.count > longestName else { return name }
        let head = name.prefix(longestName - 3)
        let words = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return words.trimmingCharacters(in: .whitespaces) + "..."
    }

    private static func start(_ byHand: ManualStart) -> Start {
        let shown: ManualStart =
            switch byHand {
            case .app(let app): .app(CallApp(bundleID: app.bundleID, name: short(app.name)))
            case .everyApp: .everyApp
            }
        return Start(
            title: MeetingMenu.recordTitle(shown), press: .recordByHand(byHand),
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

    private static func records(_ start: ManualStart, short: Bool = false) -> String {
        switch start {
        case .app(let app): records(short ? Self.short(app.name) : app.name)
        case .everyApp: "Records all sound on this Mac and your microphone"
        }
    }

    private static func records(_ name: String) -> String {
        "Records \(name) and your microphone"
    }
}
