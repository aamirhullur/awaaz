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
    /// Checks every file's permissions and removes the audio no take names, in the background, after the store is in use; the task ends with how many files it removed, once it is done or the store closes. `gate` holds it between two files.
    public func startHousekeeping(through gate: HousekeepingGate? = nil) -> Task<Int, Never> {
        Task {
            await Blocking.run(qos: .utility) { self.keepHouse(passing: { gate?.pass() ?? true }) }
        }
    }

    // ADR 0007 D122
    @discardableResult
    func keepHouse(
        passing: () -> Bool = { true }, reached: (HousekeepingPoint) -> Void = { _ in }
    ) -> Int {
        var sealed: [String] = []
        // ADR 0007 D122
        let goesOn = {
            guard passing() else { return false }
            if [.pausing, .bulkPausing].contains(StoreTrace.trial) { self.queue.waitForOthers() }
            return !self.queue.isClosing
        }
        FolderLock.apply(to: directory, while: goesOn) { folder, name in
            guard sweepsAudio, folder == Self.takesDirectoryName, Self.isSealedAudio(name) else {
                return
            }
            reached(.walking)
            sealed.append(name)
        }
        StoreTrace.walked()
        reached(.listed)
        do {
            // ADR 0007 D122
            return try removeUnclaimedAudio(
                among: sealed.isEmpty ? nil : sealed, changedBefore: openedAt, passing: passing,
                reached: reached)
        } catch TakeStoreError.closed {
            Log.store.info("housekeeping ended early: the store closed or the app is quitting")
        } catch {
            Log.store.error("audio no take names not removed: \(error)")
        }
        return 0
    }
}
