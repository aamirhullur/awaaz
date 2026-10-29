import Foundation
import Security
import os

/// Keeps the DataKey in the data-protection keychain so only this signed app can read it.
///
/// The item is a generic password for service "com.razah.awaaz", account "data-key", in the
/// app's default data-protection access group (the application identifier from the embedded
/// provisioning profile), readable after first unlock on this device only. Reads retry with
/// backoff while the keychain is briefly locked at login. A missing entitlement surfaces as
/// `KeyCustodyError.keychainUnavailable` so the app can fall back to `EnclaveKeyCustody`.
public struct KeychainKeyCustody: KeyCustody {
    static let service = "com.razah.awaaz"
    static let account = "data-key"
    /// Seconds to wait before each retry of a read the keychain refused as not ready.
    static let backoff: [TimeInterval] = [0.1, 0.3, 0.9]

    private let items: any KeychainItems
    private let pause: @Sendable (TimeInterval) -> Void

    /// Custody backed by the system keychain.
    public init() {
        self.init(items: SystemKeychain(), pause: { Thread.sleep(forTimeInterval: $0) })
    }

    init(items: some KeychainItems, pause: @escaping @Sendable (TimeInterval) -> Void) {
        self.items = items
        self.pause = pause
    }

    public func loadOrCreate() throws -> DataKey {
        if let existing = try read() {
            return existing
        }
        let fresh = DataKey.random()
        let status = items.add(Self.addAttributes(data: fresh.data))
        switch status {
        case errSecSuccess:
            Log.store.info("Created the data key in the keychain")
            return fresh
        case errSecDuplicateItem:
            // Another instance created the key between the read and the add; use theirs.
            guard let theirs = try read() else {
                throw KeyCustodyError.keychain(status: errSecItemNotFound)
            }
            return theirs
        default:
            throw Self.error(for: status)
        }
    }

    /// The stored key, or nil when no item exists yet.
    private func read() throws -> DataKey? {
        var attempt = 0
        while true {
            let (status, data) = items.copyData(matching: Self.query)
            switch status {
            case errSecSuccess:
                return try DataKey(data: data ?? Data())
            case errSecItemNotFound:
                return nil
            default:
                if Self.isTransient(status), attempt < Self.backoff.count {
                    Log.store.notice("Keychain not ready (\(status)), retrying")
                    pause(Self.backoff[attempt])
                    attempt += 1
                    continue
                }
                throw Self.error(for: status)
            }
        }
    }

    /// Statuses the keychain returns while it is still unlocking at login.
    static func isTransient(_ status: OSStatus) -> Bool {
        status == errSecInteractionNotAllowed || status == errSecNotAvailable
    }

    static func error(for status: OSStatus) -> KeyCustodyError {
        switch status {
        case errSecMissingEntitlement, errSecNotAvailable:
            .keychainUnavailable(status: status)
        default:
            .keychain(status: status)
        }
    }

    static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
        ]
    }

    static func addAttributes(data: Data) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
    }
}
