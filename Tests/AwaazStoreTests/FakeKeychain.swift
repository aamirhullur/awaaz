import Foundation
import Security
import Synchronization

@testable import AwaazStore

final class FakeKeychain: KeychainItems, Sendable {
    struct AddedItem: Sendable, Equatable {
        var itemClass: String?
        var service: String?
        var account: String?
        var accessible: String?
        var usesDataProtection: Bool?
        var accessGroup: String?
        var data: Data?

        init(_ attributes: [String: Any]) {
            itemClass = attributes[kSecClass as String] as? String
            service = attributes[kSecAttrService as String] as? String
            account = attributes[kSecAttrAccount as String] as? String
            accessible = attributes[kSecAttrAccessible as String] as? String
            usesDataProtection = attributes[kSecUseDataProtectionKeychain as String] as? Bool
            accessGroup = attributes[kSecAttrAccessGroup as String] as? String
            data = attributes[kSecValueData as String] as? Data
        }
    }

    struct State: Sendable {
        var stored: Data?
        var readStatuses: [OSStatus]
        var addStatus: OSStatus?
        // ADR 0007 D67
        var storedOnAdd: Data?
        var added: [AddedItem] = []
    }

    private let state: Mutex<State>

    init(
        stored: Data? = nil, readStatuses: [OSStatus] = [], addStatus: OSStatus? = nil,
        storedOnAdd: Data? = nil
    ) {
        state = Mutex(
            State(
                stored: stored, readStatuses: readStatuses, addStatus: addStatus,
                storedOnAdd: storedOnAdd))
    }

    var stored: Data? {
        state.withLock { $0.stored }
    }

    var added: [AddedItem] {
        state.withLock { $0.added }
    }

    func copyData(matching query: [String: Any]) -> (status: OSStatus, data: Data?) {
        state.withLock { state in
            if !state.readStatuses.isEmpty {
                return (state.readStatuses.removeFirst(), nil)
            }
            guard let stored = state.stored else {
                return (errSecItemNotFound, nil)
            }
            return (errSecSuccess, stored)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        let item = AddedItem(attributes)
        return state.withLock { state in
            state.added.append(item)
            if let status = state.addStatus {
                state.stored = state.storedOnAdd ?? state.stored
                return status
            }
            guard state.stored == nil else {
                return errSecDuplicateItem
            }
            state.stored = item.data
            return errSecSuccess
        }
    }
}

final class PauseRecorder: Sendable {
    private let values = Mutex<[TimeInterval]>([])

    func record(_ interval: TimeInterval) {
        values.withLock { $0.append(interval) }
    }

    var all: [TimeInterval] {
        values.withLock { $0 }
    }
}
