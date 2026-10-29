import CryptoKit
import Foundation

/// The single 256-bit secret every other key in the store is derived from.
public struct DataKey: Sendable, Equatable {
    /// The number of bytes a DataKey occupies on disk or in the keychain.
    public static let byteCount = 32

    /// The raw key material, always 256 bits.
    public let bytes: SymmetricKey

    /// Wraps existing 256-bit key material; use `random()` for a fresh key.
    public init(bytes: SymmetricKey) {
        self.bytes = bytes
    }

    /// A fresh key from the system's cryptographic random source.
    public static func random() -> DataKey {
        DataKey(bytes: SymmetricKey(size: .bits256))
    }

    /// Builds a key from stored bytes, rejecting anything but exactly 32 of them.
    init(data: Data) throws(KeyCustodyError) {
        guard data.count == Self.byteCount else {
            throw .corruptKey(byteCount: data.count)
        }
        self.bytes = SymmetricKey(data: data)
    }

    /// The key material as bytes, for a custody to store.
    var data: Data {
        bytes.withUnsafeBytes { Data($0) }
    }

    /// Unlocks awaaz.sqlite; derived so the database and the audio files never share a key.
    var databaseKey: SymmetricKey {
        derived(info: "awaaz-database")
    }

    /// Seals the audio files under takes/.
    var fileKey: SymmetricKey {
        derived(info: "awaaz-takes")
    }

    private func derived(info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: bytes, info: Data(info.utf8), outputByteCount: Self.byteCount)
    }
}
