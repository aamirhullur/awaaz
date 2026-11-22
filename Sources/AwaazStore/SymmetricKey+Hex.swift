import CryptoKit

extension SymmetricKey {
    // ADR 0007 D55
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
