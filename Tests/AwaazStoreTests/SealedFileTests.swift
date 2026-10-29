import CryptoKit
import Foundation
import Testing

@testable import AwaazStore

@Suite struct SealedFileTests {
    let key = SymmetricKey(size: .bits256)

    @Test(arguments: [0, 1, 17, 4096, 70_000])
    func roundTripsAndHasNoncePlusTagOverhead(byteCount: Int) throws {
        let plain = randomBytes(byteCount)
        let sealed = SealedFile.seal(plain, key: key)
        #expect(sealed.count == byteCount + SealedFile.nonceLength + SealedFile.tagLength)
        #expect(try SealedFile.open(sealed, key: key) == plain)
    }

    @Test func drawsAFreshNonceEverySeal() {
        let plain = Data("same words".utf8)
        let first = SealedFile.seal(plain, key: key)
        let second = SealedFile.seal(plain, key: key)
        #expect(first != second)
        #expect(first.prefix(SealedFile.nonceLength) != second.prefix(SealedFile.nonceLength))
    }

    @Test(arguments: [0, 12, 20, 40])
    func rejectsAFlippedByte(offset: Int) {
        let plain = randomBytes(32)
        var sealed = SealedFile.seal(plain, key: key)
        sealed[offset] ^= 0x01
        #expect(throws: SealedFileError.authenticationFailed) {
            try SealedFile.open(sealed, key: key)
        }
    }

    @Test func rejectsTheWrongKey() {
        let sealed = SealedFile.seal(randomBytes(64), key: key)
        #expect(throws: SealedFileError.authenticationFailed) {
            try SealedFile.open(sealed, key: SymmetricKey(size: .bits256))
        }
    }

    @Test(arguments: [0, 11, 27])
    func rejectsABlobShorterThanNoncePlusTag(byteCount: Int) {
        #expect(throws: SealedFileError.truncated(byteCount: byteCount)) {
            try SealedFile.open(randomBytes(byteCount), key: key)
        }
    }
}
