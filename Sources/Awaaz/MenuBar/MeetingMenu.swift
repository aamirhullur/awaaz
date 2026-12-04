import Foundation

// ADR 0010 D102
struct CallApp: Equatable, Hashable {
    let bundleID: String
    let name: String

    // ADR 0017 D24
    static func offered(usingMicrophone apps: Set<String>, running: [AppCatalog.Entry]) -> [CallApp]
    {
        let names = Dictionary(
            running.map { ($0.bundleID, $0.name) }, uniquingKeysWith: { first, _ in first })
        return apps.compactMap { id in
            guard !AppFlavor.isAwaaz(id), let name = names[id] else { return nil }
            return CallApp(bundleID: id, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

// ADR 0011 D359
struct MeetingMenu: Equatable {
    enum Item: Equatable {
        case line(String)
        case record(CallApp)
        case stop
    }

    let items: [Item]

    init(phase: MeetingCoordinator.Phase, callApps: [CallApp], failure: String?, now: Date) {
        switch phase {
        case .idle:
            items = (failure.map { [.line($0)] } ?? []) + callApps.map(Item.record)
        case .starting(let appName):
            items = [.line("Starting to record \(appName)")]
        case .recording(let recording):
            let elapsed = Self.elapsed(now.timeIntervalSince(recording.startedAt))
            items = [.line("Recording \(recording.appName) call, \(elapsed)"), .stop]
        case .stopping(let recording), .sorting(let recording):
            items = [.line("Finishing \(recording.appName) call")]
        }
    }

    static func recordTitle(_ app: CallApp) -> String {
        "Record \(app.name) Call"
    }

    static let stopTitle = "Stop Recording"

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
