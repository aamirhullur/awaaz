import Foundation
import Security
import Testing

@testable import AwaazStore

@Suite struct KeychainKeyCustodyTests {
    let pauses = PauseRecorder()

    private func custody(over keychain: FakeKeychain) -> KeychainKeyCustody {
        KeychainKeyCustody(items: keychain, pause: { [pauses] in pauses.record($0) })
    }

    @Test func createsAndStoresAKeyWhenNoneExists() throws {
        let keychain = FakeKeychain()
        let key = try custody(over: keychain).loadOrCreate()
        #expect(key.data.count == DataKey.byteCount)
        #expect(keychain.stored == key.data)
        #expect(pauses.all.isEmpty)
    }

    @Test func addsAGenericPasswordWithNoAccessGroup() throws {
        let keychain = FakeKeychain()
        _ = try custody(over: keychain).loadOrCreate()
        let item = try #require(keychain.added.first)
        #expect(item.itemClass == kSecClassGenericPassword as String)
        #expect(item.service == "com.razah.awaaz")
        #expect(item.account == "data-key")
        #expect(item.usesDataProtection == true)
        #expect(item.accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(item.accessGroup == nil)
        #expect(KeychainKeyCustody.query[kSecAttrAccessGroup as String] == nil)
    }

    @Test func returnsTheExistingKeyWithoutAdding() throws {
        let existing = DataKey.random()
        let keychain = FakeKeychain(stored: existing.data)
        #expect(try custody(over: keychain).loadOrCreate() == existing)
        #expect(keychain.added.isEmpty)
    }

    @Test func retriesWithBackoffWhileTheKeychainIsNotReady() throws {
        let existing = DataKey.random()
        let keychain = FakeKeychain(
            stored: existing.data, readStatuses: [errSecInteractionNotAllowed, errSecNotAvailable])
        #expect(try custody(over: keychain).loadOrCreate() == existing)
        #expect(pauses.all == [0.1, 0.3])
    }

    @Test func givesUpAfterThreeRetries() throws {
        let locked = Array(repeating: errSecInteractionNotAllowed, count: 4)
        let keychain = FakeKeychain(stored: DataKey.random().data, readStatuses: locked)
        #expect(throws: KeyCustodyError.keychain(status: errSecInteractionNotAllowed)) {
            try custody(over: keychain).loadOrCreate()
        }
        #expect(pauses.all == [0.1, 0.3, 0.9])
    }

    @Test func persistentNotAvailableIsUnavailable() throws {
        let gone = Array(repeating: errSecNotAvailable, count: 4)
        let keychain = FakeKeychain(readStatuses: gone)
        #expect(throws: KeyCustodyError.keychainUnavailable(status: errSecNotAvailable)) {
            try custody(over: keychain).loadOrCreate()
        }
        #expect(pauses.all == [0.1, 0.3, 0.9])
    }

    @Test func missingEntitlementOnReadIsUnavailableWithoutRetry() throws {
        let keychain = FakeKeychain(readStatuses: [errSecMissingEntitlement])
        #expect(throws: KeyCustodyError.keychainUnavailable(status: errSecMissingEntitlement)) {
            try custody(over: keychain).loadOrCreate()
        }
        #expect(pauses.all.isEmpty)
    }

    @Test func missingEntitlementOnAddIsUnavailable() throws {
        let keychain = FakeKeychain(addStatus: errSecMissingEntitlement)
        #expect(throws: KeyCustodyError.keychainUnavailable(status: errSecMissingEntitlement)) {
            try custody(over: keychain).loadOrCreate()
        }
    }

    @Test func otherStatusesSurfaceAsKeychainErrors() throws {
        let keychain = FakeKeychain(readStatuses: [errSecAuthFailed])
        #expect(throws: KeyCustodyError.keychain(status: errSecAuthFailed)) {
            try custody(over: keychain).loadOrCreate()
        }
        #expect(pauses.all.isEmpty)
    }

    @Test func rejectsAnItemOfTheWrongSize() throws {
        let keychain = FakeKeychain(stored: Data(repeating: 7, count: 5))
        #expect(throws: KeyCustodyError.corruptKey(byteCount: 5)) {
            try custody(over: keychain).loadOrCreate()
        }
    }

    @Test func aLostRaceOnAddReadsTheWinner() throws {
        let winner = DataKey.random()
        let keychain = FakeKeychain(addStatus: errSecDuplicateItem, storedOnAdd: winner.data)
        #expect(try custody(over: keychain).loadOrCreate() == winner)
    }
}
