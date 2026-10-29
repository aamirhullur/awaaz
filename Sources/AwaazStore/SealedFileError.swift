/// Why a sealed blob could not be opened.
public enum SealedFileError: Error, Sendable, Equatable {
    /// The blob is shorter than a nonce plus a tag, so it was never a whole sealed file.
    case truncated(byteCount: Int)
    /// The tag did not verify: a different key, or bytes changed since sealing.
    case authenticationFailed
    /// CryptoKit refused the blob or the key for another reason.
    case unopenable(reason: String)
}
