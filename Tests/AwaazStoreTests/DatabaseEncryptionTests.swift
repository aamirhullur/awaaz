import Foundation
import SQLite3
import Testing

@testable import AwaazStore

@Suite struct DatabaseEncryptionTests {
    @Test func databaseFileIsNotReadableAsPlainSQLite() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.addWord("razah")
            let url = directory.appending(path: "awaaz.sqlite")
            let bytes = try Data(contentsOf: url)
            #expect(bytes.prefix(16) != Data("SQLite format 3\0".utf8))
            #expect(!bytes.contains(Data("razah".utf8)))
            #expect(!bytes.contains(Data("vocabulary_words".utf8)))

            var handle: OpaquePointer?
            let path = url.path(percentEncoded: false)
            #expect(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
            defer { sqlite3_close(handle) }
            let result = sqlite3_exec(handle, "SELECT count(*) FROM sqlite_master", nil, nil, nil)
            #expect(result == SQLITE_NOTADB)
        }
    }
}
