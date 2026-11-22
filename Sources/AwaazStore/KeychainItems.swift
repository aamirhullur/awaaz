import Foundation

// ADR 0007 D42
protocol KeychainItems: Sendable {
    func copyData(matching query: [String: Any]) -> (status: OSStatus, data: Data?)
    func add(_ attributes: [String: Any]) -> OSStatus
}
