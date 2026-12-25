import AwaazCore
import Foundation
import os

// ADR 0007 D122
/// A point the housekeeping has reached, with the store free for any other access.
enum HousekeepingPoint: Hashable {
    case listed, readingClaims, removing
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
        FolderLock.apply(to: directory, while: { !queue.isClosing }) { folder, name in
            guard sweepsAudio, folder == Self.takesDirectoryName, Self.isSealedAudio(name) else {
                return
            }
            sealed.append(name)
        }
        reached(.listed)
        do {
            // ADR 0007 D122
            return try removeUnclaimedAudio(
                among: sealed.isEmpty ? nil : sealed, reached: reached)
        } catch TakeStoreError.closed {
            Log.store.info("housekeeping ended early: the store closed")
        } catch {
            Log.store.error("audio no take names not removed: \(error)")
        }
        return 0
    }
}
