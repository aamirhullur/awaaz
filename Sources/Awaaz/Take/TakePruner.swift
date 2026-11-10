import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation
import os

/// Keep takes for, applied: deletes the takes, and their audio, that started before the
/// setting's window, at launch once the store is open, when the setting changes, after every
/// stored take, and once more when the oldest kept take comes due. Never while a take is in
/// flight; the take's own store runs it again once it lands. The dictionary, what it learned
/// and the profiles are never touched. The same pass drops the pending fixes too old to count
/// as evidence, whatever the setting, so they do not pile up for good.
///
/// Don't keep leaves the take this launch stored last, so Copy Last Take, Paste again and Fix a
/// word still have it, and deletes it when the next take is stored, at quit, or at the next
/// launch, whichever comes first.
final class TakePruner {
    /// The history store once it is open.
    var store: TakeStore?
    /// The setting in force.
    var retention: TakeRetention = .forever
    /// The take this launch stored last, which Don't keep leaves until the next.
    private(set) var lastStored: UUID?
    /// Whether a take is recording, being heard or being stored; nothing is pruned then.
    var isTakeInFlight: () -> Bool = { false }
    /// Runs after takes were deleted, to read the history again.
    var pruned: () -> Void = {}
    /// The one wait for the oldest kept take to come due; no polling.
    private var wake: Task<Void, Never>?
    private let logger = Logger.app

    /// How many takes switching to `retention` would delete now, for the question asked first.
    func count(for retention: TakeRetention) -> Int {
        guard let store, let cutoff = retention.cutoff(now: AppClock.now) else { return 0 }
        do {
            return try store.countTakes(startedBefore: cutoff, keeping: kept(for: retention))
        } catch {
            logger.error("takes past keeping not counted: \(error)")
            return 0
        }
    }

    /// Notes a take just stored, then prunes.
    func stored(_ id: UUID) {
        lastStored = id
        prune()
    }

    /// Deletes every take past keeping, off the main actor, unless a take is in flight.
    func prune() {
        wake?.cancel()
        wake = nil
        guard let store else { return }
        let cutoff = retention.cutoff(now: AppClock.now)
        guard !isTakeInFlight() else {
            if cutoff != nil { logger.info("prune waits for the take in flight") }
            return
        }
        let retention = retention
        let kept = kept(for: retention)
        let stale = AppClock.now.addingTimeInterval(-FixLearner.evidenceWindow)
        Task {
            do {
                let expired = try await Self.expireFixes(in: store, before: stale)
                if expired > 0 { logger.info("dropped \(expired) pending fixes too old to count") }
            } catch {
                logger.error("old pending fixes not dropped: \(error)")
            }
            guard let cutoff else { return }
            do {
                let removed = try await Self.delete(from: store, before: cutoff, keeping: kept)
                if removed > 0 {
                    logger.info("removed \(removed) takes past keeping (\(retention.rawValue))")
                    pruned()
                }
                scheduleWake(store: store)
            } catch {
                logger.error("takes past keeping not removed: \(error)")
            }
        }
    }

    /// Deletes every take at once when Don't keep is on, as the app quits, the last one too.
    func pruneAtQuit() {
        guard retention == .dontKeep, let store else { return }
        do {
            try store.deleteTakes(startedBefore: AppClock.now)
        } catch {
            logger.error("takes not removed at quit: \(error)")
        }
    }

    /// The take a prune to `retention` leaves: Don't keep's last stored take, none otherwise.
    private func kept(for retention: TakeRetention) -> UUID? {
        retention == .dontKeep ? lastStored : nil
    }

    /// Waits until the oldest kept take comes due, then prunes again. A frozen test clock and
    /// Don't keep, whose takes go as the next one lands, wait for nothing.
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

    @concurrent
    private nonisolated static func delete(
        from store: TakeStore, before cutoff: Date, keeping kept: UUID?
    ) async throws -> Int {
        try store.deleteTakes(startedBefore: cutoff, keeping: kept)
    }

    @concurrent
    private nonisolated static func expireFixes(
        in store: TakeStore, before date: Date
    ) async throws -> Int {
        try store.expirePendingFixes(before: date)
    }

    /// The shortest wait for a take coming due, so a clock that moved never spins.
    private static let leastWait: TimeInterval = 60
}
