import CryptoKit
import Foundation

/// AES-256-GCM sealing for files at rest.
///
/// A sealed blob is `AES.GCM.SealedBox.combined`: a 12-byte nonce, then the ciphertext
/// (the same length as the plaintext), then the 16-byte authentication tag. Every call to
/// `seal` draws a fresh random nonce, so sealing the same bytes twice gives different blobs.
public enum SealedFile {
    /// Bytes of nonce at the start of a sealed blob.
    public static let nonceLength = 12
    /// Bytes of authentication tag at the end of a sealed blob.
    public static let tagLength = 16

    /// Seals `data` under `key`, which must be 128, 192 or 256 bits (a DataKey always is).
    public static func seal(_ data: Data, key: SymmetricKey) -> Data {
        do {
            let box = try AES.GCM.seal(data, using: key, nonce: AES.GCM.Nonce())
            // `combined` is nil only for a non-standard nonce size; AES.GCM.Nonce() is 12 bytes.
            guard let combined = box.combined else {
                preconditionFailure("AES.GCM.Nonce() produced a nonce of a non-standard size")
            }
            return combined
        } catch {
            preconditionFailure("AES.GCM rejected a \(key.bitCount)-bit key: \(error)")
        }
    }

    /// Opens a blob produced by `seal`, verifying the tag before returning the plaintext.
    public static func open(_ data: Data, key: SymmetricKey) throws -> Data {
        guard data.count >= nonceLength + tagLength else {
            throw SealedFileError.truncated(byteCount: data.count)
        }
        do {
            return try AES.GCM.open(try AES.GCM.SealedBox(combined: data), using: key)
        } catch CryptoKitError.authenticationFailure {
            throw SealedFileError.authenticationFailed
        } catch {
            throw SealedFileError.unopenable(reason: "\(error)")
        }
    }
}
