import AwaazCore
import Darwin
import Foundation
import os

// ADR 0007 D122
enum HousekeepingPoint: String {
    case walking, listed, readingClaims, removing, removed
}

extension TakeStore {
    // ADR 0007 D122
    /// Checks every file's permissions and removes the audio no take names, in the background, after the store is in use; the task ends with how many files it removed, once it is done or the store closes.
    public func startHousekeeping() -> Task<Int, Never> {
        Task { await Blocking.run(qos: .utility) { self.keepHouse() } }
    }

    // ADR 0007 D122
    @discardableResult
    func keepHouse(reached: (HousekeepingPoint) -> Void = { _ in }) -> Int {
        var sealed: [String] = []
        // ADR 0007 D122
        let goesOn = {
            if StoreTrace.trial != .plain { self.queue.waitForOthers() }
            return !self.queue.isClosing
        }
        let policy = getiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD)
        if StoreTrace.trial == .throttled {
            setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD, IOPOL_THROTTLE)
        }
        FolderLock.apply(to: directory, while: goesOn) { folder, name in
            guard sweepsAudio, folder == Self.takesDirectoryName, Self.isSealedAudio(name) else {
                return
            }
            reached(.walking)
            sealed.append(name)
        }
        setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD, policy)
        reached(.listed)
        do {
            // ADR 0007 D122
            return try removeUnclaimedAudio(
                among: sealed.isEmpty ? nil : sealed, changedBefore: openedAt, reached: reached)
        } catch TakeStoreError.closed {
            Log.store.info("housekeeping ended early: the store closed")
        } catch {
            Log.store.error("audio no take names not removed: \(error)")
        }
        return 0
    }
}
