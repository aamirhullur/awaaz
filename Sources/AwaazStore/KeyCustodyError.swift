import Foundation

/// Why a KeyCustody could not produce a DataKey.
public enum KeyCustodyError: Error, Sendable, Equatable {
    /// The data-protection keychain refused the app, either for lack of the entitlement
    /// (errSecMissingEntitlement) or because there is no keychain to talk to
    /// (errSecNotAvailable). The app falls back to `EnclaveKeyCustody`.
    case keychainUnavailable(status: OSStatus)
    /// Any other keychain failure, with the status SecItem returned.
    case keychain(status: OSStatus)
    /// This machine has no Secure Enclave.
    case enclaveUnavailable
    /// The Secure Enclave rejected a key operation.
    case enclave(reason: String)
    /// The stored key material was not 32 bytes long.
    case corruptKey(byteCount: Int)
    /// A file backing the custody could not be read, opened or written.
    case file(path: String, reason: String)
}
