import AwaazCore
import AwaazRemote
import Foundation
import Observation

// ADR 0010 D105
@Observable final class RecentRequests {
    struct Entry: Identifiable, Equatable {
        let id: Int
        let caller: String?
        let what: Ask.What
        let at: Date
        let refused: Bool

        var access: Access { what.access }

        var callerName: String { caller ?? "A program" }

        var summary: String {
            switch what {
            case .hearFile: "Hear a file"
            case .listMeetings: "List meetings"
            case .readMeeting: "Read a meeting"
            case .meetCall: "Names from a Meet call"
            }
        }
    }

    static let limit = 20

    private(set) var entries: [Entry] = []
    @ObservationIgnored private var count = 0

    func note(_ ask: Ask, refused: Bool, at time: Date = AppClock.now) {
        count += 1
        entries.insert(
            Entry(id: count, caller: ask.caller, what: ask.what, at: time, refused: refused),
            at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }
}
