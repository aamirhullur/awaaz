import Foundation
import Security
import os

// ADR 0007 D86
/// Keeps the DataKey in the data-protection keychain so only this signed app can read it.
public struct KeychainKeyCustody: KeyCustody {
    static let service = "com.razah.awaaz"
    static let account = "data-key"
    // ADR 0007 D43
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
            // ADR 0007 D44
            guard let theirs = try read() else {
                throw KeyCustodyError.keychain(status: errSecItemNotFound)
            }
            return theirs
        default:
            throw Self.error(for: status)
        }
    }

    private func read() throws -> DataKey? {
        var pauses = Self.backoff[...]
        while true {
            let (status, data) = items.copyData(matching: Self.query)
            switch status {
            case errSecSuccess:
                return try DataKey(data: data ?? Data())
            case errSecItemNotFound:
                return nil
            // ADR 0007 D45
            case errSecInteractionNotAllowed, errSecNotAvailable:
                guard let wait = pauses.popFirst() else { throw Self.error(for: status) }
                Log.store.notice("Keychain not ready (\(status)), retrying")
                pause(wait)
            default:
                throw Self.error(for: status)
            }
        }
    }

    static func error(for status: OSStatus) -> KeyCustodyError {
        switch status {
        case errSecMissingEntitlement, errSecNotAvailable:
            .keychainUnavailable(status: status)
        default:
            .keychain(status: status)
        }
    }

    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    static var query: [String: Any] {
        var query = item
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        return query
    }

    private static func addAttributes(data: Data) -> [String: Any] {
        var attributes = item
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecValueData as String] = data
        return attributes
    }
}
