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
        guard !isTakeInFlight() else {
            if cutoff != nil || meetingCutoff != nil {
                logger.info("prune waits for the take in flight")
            }
            return
        }
        let retention = retention
        let meetingRetention = meetingRetention
        let kept = kept(for: retention)
        let stale = AppClock.now.addingTimeInterval(-FixLearner.evidenceWindow)
        pruning = Task {
            var changedHistory = false
            defer { if changedHistory { pruned() } }
            do {
                let expired = try await Self.expireFixes(in: store, before: stale)
                if expired > 0 {
                    logger.info("dropped \(expired) pending fixes too old to count")
                    changedHistory = true
                }
            } catch {
                logger.error("old pending fixes not dropped: \(error)")
            }
            if let meetingCutoff {
                do {
                    let removed = try await Self.deleteMeetings(from: store, before: meetingCutoff)
                    if removed > 0 {
                        logger.info(
                            "removed \(removed) meetings past keeping (\(meetingRetention.rawValue))"
                        )
                        changedHistory = true
                    }
                } catch {
                    logger.error("meetings past keeping not removed: \(error)")
                    // ADR 0007 D124
                    changedHistory = true
                }
            }
            guard let cutoff else { return }
            do {
                let removed = try await Self.delete(from: store, before: cutoff, keeping: kept)
                if removed > 0 {
                    logger.info("removed \(removed) takes past keeping (\(retention.rawValue))")
                    changedHistory = true
                }
                scheduleWake(store: store)
            } catch {
                logger.error("takes past keeping not removed: \(error)")
                // ADR 0007 D124
                changedHistory = true
            }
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

    // ADR 0012 D75
    private nonisolated static func delete(
        from store: TakeStore, before cutoff: Date, keeping kept: UUID?
    ) async throws -> Int {
        try await store.onQueue { store in
            try store.deleteTakes(startedBefore: cutoff, keeping: kept)
        }
    }

    // ADR 0012 D75
    private nonisolated static func deleteMeetings(
        from store: TakeStore, before cutoff: Date
    ) async throws -> Int {
        try await store.onQueue { store in try store.deleteMeetings(startedBefore: cutoff) }
    }

    // ADR 0012 D75
    private nonisolated static func expireFixes(
        in store: TakeStore, before date: Date
    ) async throws -> Int {
        try await store.onQueue { store in try store.expirePendingFixes(before: date) }
    }

    // ADR 0001 D59
    private static let leastWait: TimeInterval = 60
}
