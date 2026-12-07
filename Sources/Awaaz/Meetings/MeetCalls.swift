import AwaazMeetings
import AwaazRemote
import Foundation
import Observation
import os

// ADR 0017 D27
@Observable
final class MeetCalls {
    static let limit = 8

    private(set) var calls: [Int: MeetSignals] = [:]
    @ObservationIgnored var now: () -> Date = Date.init

    /// The newest call the person is still on, if any.
    var live: MeetSignals? {
        calls.filter { $0.value.leftAt == nil }.max { $0.key < $1.key }?.value
    }

    func receive(_ signal: MeetSignal, call: Int) {
        if calls[call] == nil {
            calls = calls.filter { $0.value.leftAt == nil }
            if calls.count >= Self.limit, let oldest = calls.keys.min() {
                calls[oldest] = nil
            }
            calls[call] = MeetSignals()
            Logger.app.notice("a Meet call began sending names")
        }
        switch signal {
        case .roster(let names, let code):
            calls[call]?.list(names, code: code)
        case .speaking(let name, let start):
            calls[call]?.speaking(name, at: Self.date(start))
        case .stopped(let name, let end):
            calls[call]?.stopped(name, at: Self.date(end))
        case .muted(let value):
            calls[call]?.mute(value)
        case .left:
            calls[call]?.leave(at: now())
            Logger.app.notice("a Meet call ended")
        }
    }

    private static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}
