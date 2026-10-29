import Foundation

/// The two SecItem calls KeychainKeyCustody makes, so tests can stand in for the keychain.
protocol KeychainItems: Sendable {
    /// SecItemCopyMatching for one item's data.
    func copyData(matching query: [String: Any]) -> (status: OSStatus, data: Data?)
    /// SecItemAdd.
    func add(_ attributes: [String: Any]) -> OSStatus
}
