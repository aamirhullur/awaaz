import CryptoKit

extension SymmetricKey {
    /// The key bytes as lowercase hex, the form SQLCipher's raw key takes.
    var hexString: String {
        let digits = Array("0123456789abcdef")
        return withUnsafeBytes { bytes in
            var hex = ""
            hex.reserveCapacity(bytes.count * 2)
            for byte in bytes {
                hex.append(digits[Int(byte >> 4)])
                hex.append(digits[Int(byte & 0x0f)])
            }
            return hex
        }
    }
}
