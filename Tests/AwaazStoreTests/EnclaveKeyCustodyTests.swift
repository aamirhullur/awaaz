import CryptoKit
import Foundation
import Testing

@testable import AwaazStore

@Suite struct EnclaveKeyCustodyTests {
    @Test(.enabled(if: SecureEnclave.isAvailable))
    func createsThenReloadsTheSameKey() throws {
        try withTemporaryDirectory { directory in
            let custody = EnclaveKeyCustody(directory: directory)
            let first = try custody.loadOrCreate()
            #expect(try custody.loadOrCreate() == first)
            #expect(try EnclaveKeyCustody(directory: directory).loadOrCreate() == first)
            let files = try FileManager.default.contentsOfDirectory(atPath: directory.path())
            #expect(Set(files) == ["enclave.key", "data.key.sealed"])
        }
    }

    @Test(.enabled(if: SecureEnclave.isAvailable))
    func keyFilesAndTheDirectoryTheyCreateAreOwnerOnly() throws {
        try withTemporaryDirectory { directory in
            let store = directory.appending(path: "Awaaz")
            _ = try EnclaveKeyCustody(directory: store).loadOrCreate()
            #expect(try posixPermissions(of: store) == 0o700)
            #expect(try posixPermissions(of: store.appending(path: "enclave.key")) == 0o600)
            #expect(try posixPermissions(of: store.appending(path: "data.key.sealed")) == 0o600)
            let files = try FileManager.default.contentsOfDirectory(atPath: store.path())
            #expect(Set(files) == ["enclave.key", "data.key.sealed"])
        }
    }

    @Test(.enabled(if: SecureEnclave.isAvailable))
    func rejectsATamperedSealedKey() throws {
        try withTemporaryDirectory { directory in
            let custody = EnclaveKeyCustody(directory: directory)
            _ = try custody.loadOrCreate()
            let sealedURL = directory.appending(path: "data.key.sealed")
            var sealed = try Data(contentsOf: sealedURL)
            sealed[sealed.count - 1] ^= 0x01
            try sealed.write(to: sealedURL)
            #expect(throws: KeyCustodyError.self) {
                try custody.loadOrCreate()
            }
        }
    }

    @Test(.enabled(if: SecureEnclave.isAvailable))
    func aDifferentEnclaveKeyCannotOpenTheSealedKey() throws {
        try withTemporaryDirectory { directory in
            let custody = EnclaveKeyCustody(directory: directory)
            _ = try custody.loadOrCreate()
            try FileManager.default.removeItem(at: directory.appending(path: "enclave.key"))
            #expect(throws: KeyCustodyError.self) {
                try custody.loadOrCreate()
            }
        }
    }
}
