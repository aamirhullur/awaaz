import AwaazCore
import CommonCrypto
import CryptoKit
import Foundation
import Testing

@testable import AwaazStore

enum DecryptedPages {
    static func read(_ file: URL, key: DataKey) throws -> Data {
        let bytes = try Data(contentsOf: file)
        let page = 4096
        let reserved = 80
        let key = key.databaseKey.withUnsafeBytes { Data($0) }
        var plain = Data()
        for start in stride(from: 0, to: bytes.count, by: page) {
            let sealed = bytes[
                (start == 0 ? kCCKeySizeAES128 : start)..<(start + page - reserved)]
            let nonce = bytes[(start + page - reserved)..<(start + page - reserved + 16)]
            var out = Data(count: sealed.count)
            let status = out.withUnsafeMutableBytes { out in
                Data(sealed).withUnsafeBytes { sealed in
                    Data(nonce).withUnsafeBytes { nonce in
                        key.withUnsafeBytes { key in
                            CCCrypt(
                                CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0,
                                key.baseAddress, key.count, nonce.baseAddress, sealed.baseAddress,
                                sealed.count, out.baseAddress, out.count, nil)
                        }
                    }
                }
            }
            try #require(status == CCCryptorStatus(kCCSuccess))
            plain.append(out)
        }
        return plain
    }
}
