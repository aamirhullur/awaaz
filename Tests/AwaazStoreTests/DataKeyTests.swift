import CryptoKit
import Foundation
import Testing

@testable import AwaazStore

@Suite struct DataKeyTests {
    @Test func randomKeysAre32BytesAndDistinct() {
        let first = DataKey.random()
        let second = DataKey.random()
        #expect(first.data.count == DataKey.byteCount)
        #expect(first != second)
    }

    @Test func roundTripsThroughItsBytes() throws {
        let key = DataKey.random()
        #expect(try DataKey(data: key.data) == key)
    }

    @Test(arguments: [0, 5, 31, 33, 64])
    func rejectsAnythingBut32Bytes(byteCount: Int) {
        #expect(throws: KeyCustodyError.corruptKey(byteCount: byteCount)) {
            try DataKey(data: Data(repeating: 1, count: byteCount))
        }
    }

    @Test func derivedKeysAreStableAndDistinct() {
        let key = DataKey.random()
        #expect(key.databaseKey == key.databaseKey)
        #expect(key.fileKey == key.fileKey)
        #expect(key.databaseKey != key.fileKey)
        #expect(key.databaseKey != key.bytes)
        #expect(key.fileKey != key.bytes)
        #expect(key.databaseKey.bitCount == 256)
        #expect(key.fileKey.bitCount == 256)
    }

    @Test func hexIsLowercaseAndTwoDigitsPerByte() {
        #expect(SymmetricKey(data: Data([0x00, 0xff, 0x10, 0xab])).hexString == "00ff10ab")
        #expect(DataKey.random().databaseKey.hexString.count == 64)
    }
}
