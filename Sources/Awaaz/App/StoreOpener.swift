import AwaazStore
import Foundation
import os

/// Opens the encrypted history with the key custody this build can use. Runs off the main actor
/// because loading the key can wait on the keychain for over a second at login.
nonisolated enum StoreOpener {
    /// Where the key that seals the store is kept.
    enum Custody: String, Sendable, Equatable {
        /// The data-protection keychain, when the provisioning profile grants it.
        case keychain
        /// A key wrapped by the Secure Enclave, in a file beside the store.
        case enclave
        /// A throwaway key in a plain file, for an E2E run's throwaway store only.
        case ephemeral
    }

    /// An open store and the custody that unlocked it, for the log and the Privacy page.
    struct Opened: Sendable {
        let store: TakeStore
        let custody: Custody
    }

    /// The flavor's folder in Application Support: Awaaz, Awaaz Dev, or for an unbundled build
    /// (swift run, the test host) its own, so no two builds share a database or an enclave key.
    static var directory: URL {
        if let root = E2EMode.root { return E2EMode.storeDirectory(in: root) }
        return URL.applicationSupportDirectory.appending(path: AppFlavor.current.dataFolderName)
    }

    /// Whether the bundle embeds the provisioning profile that grants the keychain access group.
    /// build.sh puts it in Contents/, beside Resources/, which is why this is a path check.
    static var hasProvisioningProfile: Bool {
        let inContents = Bundle.main.bundleURL.appending(path: "Contents/embedded.provisionprofile")
        return Bundle.main.url(forResource: "embedded", withExtension: "provisionprofile") != nil
            || FileManager.default.fileExists(atPath: inContents.path(percentEncoded: false))
    }

    /// Where takes record their m4a until the store seals it: inside the store directory, owner
    /// only, and emptied by every sweeping open.
    static func scratchDirectory(in directory: URL) -> URL {
        directory.appending(path: "tmp")
    }

    /// Opens or creates the store: keychain custody when the profile is embedded, falling back to
    /// the Secure Enclave when the keychain refuses the entitlement, enclave custody otherwise.
    /// First it empties the scratch folder, which a crash or force quit mid-take leaves holding
    /// plaintext audio; `sweepsScratch` false keeps it, for a replay that runs beside the app.
    @concurrent
    static func open(
        directory: URL = directory, sweepsScratch: Bool = true
    ) async throws -> Opened {
        let swept = try prepare(directory, emptyingScratch: sweepsScratch)
        if swept > 0 {
            Logger.app.notice("removed \(swept) leftover recordings from the scratch folder")
        }
        if let root = E2EMode.root {
            let store = try TakeStore(directory: directory, custody: E2EMode.custody(in: root))
            Logger.app.info("store opened with ephemeral custody for an E2E run")
            return Opened(store: store, custody: .ephemeral)
        }
        if sweepsScratch, !UserDefaults.standard.bool(forKey: SettingsKey.legacyRecordingsSwept) {
            let legacy = sweepLegacyRecordings(in: FileManager.default.temporaryDirectory)
            UserDefaults.standard.set(true, forKey: SettingsKey.legacyRecordingsSwept)
            if legacy > 0 {
                Logger.app.notice("removed \(legacy) recordings from the system temporary folder")
            }
        }
        let path = directory.path(percentEncoded: false)
        if hasProvisioningProfile {
            do {
                let store = try TakeStore(directory: directory, custody: KeychainKeyCustody())
                Logger.app.info("store opened with keychain custody at \(path)")
                return Opened(store: store, custody: .keychain)
            } catch KeyCustodyError.keychainUnavailable(let status) {
                Logger.app.notice(
                    "keychain unavailable (\(status)), falling back to enclave custody")
            }
        }
        let store = try TakeStore(
            directory: directory, custody: EnclaveKeyCustody(directory: directory))
        Logger.app.info("store opened with enclave custody at \(path)")
        return Opened(store: store, custody: .enclave)
    }

    /// Creates the store directory and its scratch folder, owner only, tightening a store
    /// directory an older build made, and empties the scratch folder first when asked. Returns
    /// how many leftovers it removed.
    static func prepare(_ directory: URL, emptyingScratch: Bool) throws -> Int {
        let files = FileManager.default
        try files.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try files.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: directory.path(percentEncoded: false))
        let scratch = scratchDirectory(in: directory)
        let scratchPath = scratch.path(percentEncoded: false)
        var removed = 0
        if emptyingScratch, files.fileExists(atPath: scratchPath) {
            removed = try files.contentsOfDirectory(atPath: scratchPath).count
            try files.removeItem(at: scratch)
        }
        try files.createDirectory(
            at: scratch, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scratchPath)
        return removed
    }

    /// Removes the `awaaz-*.m4a` recordings that builds before the scratch folder left in the
    /// system temporary folder. Returns how many it removed.
    static func sweepLegacyRecordings(in temporary: URL) -> Int {
        let files = FileManager.default
        let names = (try? files.contentsOfDirectory(atPath: temporary.path(percentEncoded: false)))
        var removed = 0
        for name in names ?? [] where name.hasPrefix("awaaz-") && name.hasSuffix(".m4a") {
            if (try? files.removeItem(at: temporary.appending(path: name))) != nil {
                removed += 1
            }
        }
        return removed
    }
}
