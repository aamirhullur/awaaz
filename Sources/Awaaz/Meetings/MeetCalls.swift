import AwaazMeetings
import AwaazRemote
import Foundation
import Observation
import os

// ADR 0017 D37
@Observable
final class MeetCalls {
    /// What ties connections to one meeting: its code, or the connection until its roster names one.
    enum Key: Hashable {
        case code(String)
        case call(Int)
    }

    static let limit = 8

    private(set) var meetings: [Key: MeetSignals] = [:]
    @ObservationIgnored var now: () -> Date = Date.init
    @ObservationIgnored private var keys: [Int: Key] = [:]
    @ObservationIgnored private var members: [Key: Set<Int>] = [:]
    @ObservationIgnored private var order: [Key: Int] = [:]
    @ObservationIgnored private var begun = 0

    /// The newest call the person is still on, if any.
    var live: MeetSignals? {
        meetings.filter { $0.value.leftAt == nil }.max {
            order[$0.key, default: 0] < order[$1.key, default: 0]
        }?
        .value
    }

    func receive(_ signal: MeetSignal, call: Int) {
        let key: Key
        if let known = keys[call] {
            key = settle(call, from: known, on: signal)
        } else {
            guard signal != .left else { return }
            key = join(call, at: Self.key(for: signal, call: call))
        }
        switch signal {
        // ADR 0015 D27
        case .roster(let names, let code):
            meetings[key]?.list(names, code: code)
        case .speaking(let name, let start):
            meetings[key]?.speaking(name, at: Self.date(start))
        case .stopped(let name, let end):
            meetings[key]?.stopped(name, at: Self.date(end))
        case .muted(let value):
            meetings[key]?.mute(value)
        case .left:
            depart(call, from: key)
        }
    }

    /// Ends every call at once, as when Names from Meet is turned off.
    func end() {
        let time = now()
        for key in meetings.keys { meetings[key]?.leave(at: time) }
        keys = [:]
        members = [:]
    }

    private static func key(for signal: MeetSignal, call: Int) -> Key {
        guard case .roster(_, let code?) = signal else { return .call(call) }
        return .code(code)
    }

    // ADR 0017 D38
    private func join(_ call: Int, at key: Key) -> Key {
        if meetings[key]?.leftAt != nil || meetings[key] == nil {
            begin(key)
        }
        keys[call] = key
        members[key, default: []].insert(call)
        return key
    }

    private func begin(_ key: Key) {
        for (stale, record) in meetings where record.leftAt != nil { forget(stale) }
        if meetings.count >= Self.limit,
            let oldest = meetings.keys.min(by: { order[$0, default: 0] < order[$1, default: 0] })
        {
            forget(oldest)
        }
        begun += 1
        order[key] = begun
        meetings[key] = MeetSignals()
        Logger.app.notice("a Meet call began sending names")
    }

    private func forget(_ key: Key) {
        meetings[key] = nil
        order[key] = nil
        for call in members.removeValue(forKey: key) ?? [] { keys[call] = nil }
    }

    private func settle(_ call: Int, from known: Key, on signal: MeetSignal) -> Key {
        guard case .call = known, case .code(let code) = Self.key(for: signal, call: call) else {
            return known
        }
        let found = Key.code(code)
        let record = meetings[known] ?? MeetSignals()
        let position = order[known]
        forget(known)
        if let target = meetings[found], target.leftAt == nil {
            meetings[found]?.merge(record)
        } else {
            meetings[found] = record
            order[found] = position ?? begun
        }
        keys[call] = found
        members[found, default: []].insert(call)
        return found
    }

    private func depart(_ call: Int, from key: Key) {
        keys[call] = nil
        members[key]?.remove(call)
        guard members[key]?.isEmpty ?? true else { return }
        members[key] = nil
        meetings[key]?.leave(at: now())
        Logger.app.notice("a Meet call ended")
    }

    private static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}
