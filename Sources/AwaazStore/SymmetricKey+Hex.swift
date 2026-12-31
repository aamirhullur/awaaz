import CryptoKit
import Foundation

extension SymmetricKey {
    // ADR 0007 D55
    var hexString: String {
        withUnsafeBytes { bytes in bytes.map { String(format: "%02x", $0) }.joined() }
    }
}
