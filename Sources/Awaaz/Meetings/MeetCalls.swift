import AwaazMeetings
import AwaazRemote
import Foundation
import Observation
import os

// ADR 0017 D37
@Observable
final class MeetCalls {
    struct Meeting {
        var code: String?
        var connections: Set<Int>
        let began: Date
        var signals = MeetSignals()
    }

    static let limit = 8

    private(set) var meetings: [Meeting] = []
    // ADR 0017 D47
    @ObservationIgnored var now: () -> Date = { AppClock.now }
    // ADR 0017 D45
    @ObservationIgnored var changed: (() -> Void)?

    var live: MeetSignals? { meetings.last { $0.signals.leftAt == nil }?.signals }

    // ADR 0017 D44
    func record(from start: Date, to end: Date) -> MeetSignals? {
        meetings.last {
            $0.began <= end && ($0.signals.leftAt ?? .distantFuture) >= start
        }?
        .signals
    }

    func receive(_ signal: MeetSignal, call: Int) {
        guard let index = place(call, on: signal) else { return }
        switch signal {
        // ADR 0015 D27
        case .roster(let names, let code):
            meetings[index].signals.list(names, code: code)
        case .speaking(let name, let start):
            let before = meetings[index].signals.turns.count
            meetings[index].signals.speaking(name, at: Self.date(start))
            // ADR 0017 D44
            if before == 0, meetings[index].signals.turns.count == 1 {
                Logger.app.notice("a Meet call's first speaking mark arrived")
            }
        case .stopped(let name, let end):
            meetings[index].signals.stopped(name, at: Self.date(end))
        case .muted(let value):
            meetings[index].signals.mute(value)
        case .left:
            meetings[index].connections.remove(call)
            guard meetings[index].connections.isEmpty else { break }
            meetings[index].signals.leave(at: now())
            // ADR 0017 D44
            let ended = meetings[index].signals
            Logger.app.notice(
                "a Meet call ended with \(ended.roster.count, privacy: .public) names on its roster and \(ended.turns.count, privacy: .public) speaking marks"
            )
        }
        changed?()
    }

    func end() {
        let time = now()
        for index in meetings.indices {
            meetings[index].signals.leave(at: time)
            meetings[index].connections = []
        }
        changed?()
    }

    // ADR 0017 D38
    private func place(_ call: Int, on signal: MeetSignal) -> Int? {
        var code: String?
        if case .roster(_, let named) = signal { code = named }
        let known = meetings.firstIndex { $0.connections.contains(call) }
        if let known, code == nil || meetings[known].code != nil { return known }
        let same = meetings.firstIndex {
            code != nil && $0.code == code && $0.signals.leftAt == nil
        }
        if let same {
            meetings[same].connections.insert(call)
            guard let known else { return same }
            let before = meetings[known].signals
            meetings[same].signals.merge(before)
            meetings.remove(at: known)
        } else if let known {
            meetings[known].code = code
            meetings.removeAll { $0.code == code && $0.signals.leftAt != nil }
        } else {
            guard signal != .left else { return nil }
            meetings.removeAll { $0.signals.leftAt != nil }
            if meetings.count >= Self.limit { meetings.removeFirst() }
            meetings.append(Meeting(code: code, connections: [call], began: now()))
            Logger.app.notice("a Meet call began sending names")
        }
        return meetings.firstIndex { $0.connections.contains(call) }
    }

    private static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}
