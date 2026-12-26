import AwaazCore
import AwaazStore
import Foundation
import os

// ADR 0007 D5
nonisolated enum StoreOpener {
    enum Custody: String, Sendable, Equatable {
        // ADR 0007 D6
        case keychain
        // ADR 0007 D7
        case enclave
        // ADR 0013 D23
        case ephemeral
    }

    struct Opened: Sendable {
        let store: TakeStore
        let custody: Custody
        // ADR 0007 D122
        var housekeeping: Task<Int, Never>?
    }

    // ADR 0007 D8
    static var directory: URL {
        if let root = E2EMode.root { return E2EMode.storeDirectory(in: root) }
        return URL.applicationSupportDirectory.appending(path: AppFlavor.current.dataFolderName)
    }

    // ADR 0014 D13
    static var hasProvisioningProfile: Bool {
        let inContents = Bundle.main.bundleURL.appending(path: "Contents/embedded.provisionprofile")
        return Bundle.main.url(forResource: "embedded", withExtension: "provisionprofile") != nil
            || FileManager.default.fileExists(atPath: inContents.path(percentEncoded: false))
    }

    // ADR 0007 D9
    static func scratchDirectory(in directory: URL) -> URL {
        directory.appending(path: TakeStore.scratchDirectoryName)
    }

    // ADR 0007 D10
    nonisolated static func open(
        directory: URL = directory, sweepsScratch: Bool = true
    ) async throws -> Opened {
        // ADR 0012 D65
        try await Blocking.run(on: .global(qos: .userInitiated)) {
            var opened = try openNow(directory: directory, sweepsScratch: sweepsScratch)
            // ADR 0007 D122
            opened.housekeeping = opened.store.startHousekeeping()
            return opened
        }
    }

    private nonisolated static func openNow(directory: URL, sweepsScratch: Bool) throws -> Opened {
        let swept = try prepare(directory, emptyingScratch: sweepsScratch)
        if swept > 0 {
            Logger.app.notice("removed \(swept) leftover recordings from the scratch folder")
        }
        if let root = E2EMode.root {
            let store = try TakeStore(
                directory: directory, custody: E2EMode.custody(in: root),
                sweepsAudio: sweepsScratch)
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
                let store = try TakeStore(
                    directory: directory, custody: KeychainKeyCustody(),
                    sweepsAudio: sweepsScratch)
                Logger.app.info("store opened with keychain custody at \(path)")
                return Opened(store: store, custody: .keychain)
            } catch KeyCustodyError.keychainUnavailable(let status) {
                Logger.app.notice(
                    "keychain unavailable (\(status)), falling back to enclave custody")
            }
        }
        let store = try TakeStore(
            directory: directory, custody: EnclaveKeyCustody(directory: directory),
            sweepsAudio: sweepsScratch)
        Logger.app.info("store opened with enclave custody at \(path)")
        return Opened(store: store, custody: .enclave)
    }

    // ADR 0007 D11
    static func prepare(_ directory: URL, emptyingScratch: Bool) throws -> Int {
        try prepareFolder(directory)
        let files = FileManager.default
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

    static func prepareFolder(_ directory: URL) throws {
        let files = FileManager.default
        try files.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try files.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: directory.path(percentEncoded: false))
    }

    // ADR 0007 D12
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
