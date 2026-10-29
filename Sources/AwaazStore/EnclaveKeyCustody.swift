import CryptoKit
import Foundation
import os

/// Keeps the DataKey in a file sealed by a Secure Enclave key, for builds that lack the
/// keychain entitlement. Bound to this machine: the files are useless anywhere else.
///
/// `enclave.key` holds the enclave private key's data representation, which only this Mac's
/// enclave can use. `data.key.sealed` holds the DataKey sealed under a key derived from the
/// enclave key's agreement with its own public key. Both live in the store directory.
public struct EnclaveKeyCustody: KeyCustody {
    static let enclaveKeyName = "enclave.key"
    static let sealedKeyName = "data.key.sealed"
    static let salt = Data("awaaz-data-key".utf8)

    private let directory: URL

    /// Custody whose two files live in `directory`, created on first use.
    public init(directory: URL) {
        self.directory = directory
    }

    public func loadOrCreate() throws -> DataKey {
        guard SecureEnclave.isAvailable else {
            throw KeyCustodyError.enclaveUnavailable
        }
        let wrappingKey = try wrappingKey(from: try enclaveKey())
        let sealedURL = directory.appending(path: Self.sealedKeyName)
        if let sealed = try readIfPresent(sealedURL) {
            do {
                return try DataKey(data: try SealedFile.open(sealed, key: wrappingKey))
            } catch let error as KeyCustodyError {
                throw error
            } catch {
                throw KeyCustodyError.file(
                    path: sealedURL.path(percentEncoded: false), reason: "\(error)")
            }
        }
        let fresh = DataKey.random()
        try write(SealedFile.seal(fresh.data, key: wrappingKey), to: sealedURL)
        Log.store.info("Created an enclave-sealed data key")
        return fresh
    }

    /// The enclave key from disk, or a new one written to disk.
    private func enclaveKey() throws -> SecureEnclave.P256.KeyAgreement.PrivateKey {
        let url = directory.appending(path: Self.enclaveKeyName)
        do {
            if let representation = try readIfPresent(url) {
                return try SecureEnclave.P256.KeyAgreement.PrivateKey(
                    dataRepresentation: representation)
            }
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey()
            try write(key.dataRepresentation, to: url)
            return key
        } catch let error as KeyCustodyError {
            throw error
        } catch {
            throw KeyCustodyError.enclave(reason: "\(error)")
        }
    }

    /// A symmetric key only this enclave key can reproduce: HKDF over its agreement with itself.
    private func wrappingKey(
        from key: SecureEnclave.P256.KeyAgreement.PrivateKey
    ) throws
        -> SymmetricKey
    {
        do {
            let secret = try key.sharedSecretFromKeyAgreement(with: key.publicKey)
            return secret.hkdfDerivedSymmetricKey(
                using: SHA256.self, salt: Self.salt, sharedInfo: Data(),
                outputByteCount: DataKey.byteCount)
        } catch {
            throw KeyCustodyError.enclave(reason: "\(error)")
        }
    }

    private func readIfPresent(_ url: URL) throws(KeyCustodyError) -> Data? {
        let path = url.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw .file(path: path, reason: "\(error)")
        }
    }

    /// Creates the file owner only under a temporary name in the owner-only directory, then
    /// renames it into place, so the key never sits under its own name readable by others. The
    /// rename refuses to replace a key that is already there.
    private func write(_ data: Data, to url: URL) throws(KeyCustodyError) {
        let path = url.path(percentEncoded: false)
        let files = FileManager.default
        let temporary = directory.appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)")
        do {
            try files.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            guard
                files.createFile(
                    atPath: temporary.path(percentEncoded: false), contents: data,
                    attributes: [.posixPermissions: 0o600])
            else { throw CocoaError(.fileWriteUnknown) }
            try files.moveItem(at: temporary, to: url)
        } catch {
            try? files.removeItem(at: temporary)
            throw .file(path: path, reason: "\(error)")
        }
    }
}
