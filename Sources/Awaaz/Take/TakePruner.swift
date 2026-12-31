import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation
import os

// ADR 0001 D58
final class TakePruner {
    var store: TakeStore?
    var retention: TakeRetention = .forever
    // ADR 0007 D109
    var meetingRetention: TakeRetention = .forever
    // ADR 0007 D29
    private(set) var lastStored: UUID?
    // ADR 0007 D30
    var isTakeInFlight: () -> Bool = { false }
    var pruned: () -> Void = {}
    // ADR 0007 D31
    private var wake: Task<Void, Never>?
    private(set) var pruning: Task<Void, Never>?
    private let logger = Logger.app

    func count(for retention: TakeRetention) -> Int {
        guard let store, let cutoff = retention.cutoff(now: AppClock.now) else { return 0 }
        do {
            return try store.countTakes(startedBefore: cutoff, keeping: kept(for: retention))
        } catch {
            logger.error("takes past keeping not counted: \(error)")
            return 0
        }
    }

    func stored(_ id: UUID) {
        lastStored = id
        prune()
    }

    func prune() {
        wake?.cancel()
        wake = nil
        pruning = nil
        guard let store else { return }
        let cutoff = retention.cutoff(now: AppClock.now)
        let meetingCutoff = meetingRetention.cutoff(now: AppClock.now)
        guard !isTakeInFlight() else { return }
        let kept = kept(for: retention)
        let stale = AppClock.now.addingTimeInterval(-FixLearner.evidenceWindow)
        pruning = Task {
            let expired = await remove("pending fixes too old to count", from: store) {
                try $0.expirePendingFixes(before: stale)
            }
            var removed: [Int?] = [expired ?? 0]
            if let meetingCutoff {
                removed.append(
                    await remove("meetings past keeping", from: store) {
                        try $0.deleteMeetings(startedBefore: meetingCutoff)
                    })
            }
            if let cutoff {
                let takes = await remove("takes past keeping", from: store) {
                    try $0.deleteTakes(startedBefore: cutoff, keeping: kept)
                }
                removed.append(takes)
                if takes != nil { scheduleWake(store: store) }
            }
            // ADR 0007 D124
            if removed.contains(where: { $0 != 0 }) { pruned() }
        }
    }

    private func remove(
        _ what: String, from store: TakeStore,
        _ delete: @escaping @Sendable (TakeStore) throws -> Int
    ) async -> Int? {
        do {
            // ADR 0012 D75
            let removed = try await store.onQueue(delete)
            if removed > 0 { logger.info("removed \(removed) \(what, privacy: .public)") }
            return removed
        } catch {
            logger.error("\(what, privacy: .public) not removed: \(error)")
            return nil
        }
    }

    func pruneAtQuit() {
        guard retention == .dontKeep, let store else { return }
        do {
            try store.deleteTakes(startedBefore: AppClock.now)
        } catch {
            logger.error("takes not removed at quit: \(error)")
        }
    }

    private func kept(for retention: TakeRetention) -> UUID? {
        retention == .dontKeep ? lastStored : nil
    }

    // ADR 0007 D32
    private func scheduleWake(store: TakeStore) {
        guard !AppClock.isFrozen, let window = retention.window, window > 0,
            let oldest = try? store.oldestTakeStart()
        else { return }
        let due = oldest.addingTimeInterval(window).timeIntervalSince(AppClock.now)
        wake?.cancel()
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(due, Self.leastWait)))
            guard !Task.isCancelled else { return }
            self?.prune()
        }
    }

    // ADR 0001 D59
    private static let leastWait: TimeInterval = 60
}
