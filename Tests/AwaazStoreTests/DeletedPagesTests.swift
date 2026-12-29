import AwaazCore
import CommonCrypto
import CryptoKit
import Darwin
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D108
@Suite struct DeletedPagesTests {
    typealias Contents = [String: [[DatabaseValue]]]

    static let page = 4096
    static let roundsPerPhase = 6
    static let finished: Int32 = 3

    struct Fixture {
        let folder: URL
        let key: DataKey

        var file: URL { folder.appending(path: TakeStore.databaseName) }

        func open(sweepsAudio: Bool = true) throws -> TakeStore {
            try TakeStore(
                directory: folder, custody: InMemoryKeyCustody(key: key), sweepsAudio: sweepsAudio)
        }

        func openWithFailingCut() throws -> TakeStore {
            try TakeStore(
                directory: folder, custody: InMemoryKeyCustody(key: key), sweepsAudio: true
            ) { _, _ in
                errno = EIO
                return -1
            }
        }

        func beside() throws -> DatabaseQueue {
            try DatabaseQueue(
                path: file.path(percentEncoded: false),
                configuration: TakeStore.configuration(key: key))
        }

        func contents() throws -> Contents {
            try beside().read { db in try DeleteAllTests.contents(db) }
        }

        func size() throws -> Int { try Data(contentsOf: file).count }

        func addPastTheEnd(_ bytes: Data) throws {
            try (Data(contentsOf: file) + bytes).write(to: file)
        }

        func copy(to folder: URL) throws -> Fixture {
            try FileManager.default.copyItem(at: self.folder, to: folder)
            return Fixture(folder: folder, key: key)
        }
    }

    static func filled(in directory: URL, takes: Int = 12) throws -> Fixture {
        let fixture = Fixture(folder: directory.appending(path: "store"), key: .random())
        let store = try fixture.open()
        _ = try DeleteAllTests.fill(store, takes: takes)
        try DeleteAllTests.keep(in: store)
        try store.queue.write { try $0.execute(sql: "DELETE FROM takes WHERE rowid % 3 = 0") }
        try store.close()
        return fixture
    }

    static func checkWhole(_ store: TakeStore, has expected: [Contents]) throws {
        let isExpected = try expected.contains(DeleteAllTests.contents(of: store))
        #expect(isExpected, "a row was lost, added or changed")
        let check = try store.queue.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") }
        #expect(check == "ok")
    }

    static func setPageCount(_ count: UInt32, trusted: Bool, in fixture: Fixture) throws {
        var bytes = try Data(contentsOf: fixture.file)
        let reserved = 80
        let salt = Data(bytes[0..<16])
        let key = fixture.key.databaseKey.withUnsafeBytes { Data($0) }
        var plain = Data(
            try DeleteAllTests.decrypted(fixture.file, key: fixture.key)
                .prefix(page - reserved - 16))
        withUnsafeBytes(of: count.bigEndian) { plain.replaceSubrange(12..<16, with: $0) }
        if !trusted { plain[76] ^= 0xff }
        let nonce = Data(bytes[(page - reserved)..<(page - reserved + 16)])
        var sealed = Data(count: plain.count)
        let status = sealed.withUnsafeMutableBytes { sealed in
            plain.withUnsafeBytes { plain in
                nonce.withUnsafeBytes { nonce in
                    key.withUnsafeBytes { key in
                        CCCrypt(
                            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), 0,
                            key.baseAddress, key.count, nonce.baseAddress, plain.baseAddress,
                            plain.count, sealed.baseAddress, sealed.count, nil)
                    }
                }
            }
        }
        try #require(status == CCCryptorStatus(kCCSuccess))
        let macSalt = Data(salt.map { $0 ^ 0x3a })
        var macKey = Data(count: 32)
        let derived = macKey.withUnsafeMutableBytes { out in
            key.withUnsafeBytes { key in
                macSalt.withUnsafeBytes { salt in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), key.bindMemory(to: CChar.self).baseAddress,
                        key.count, salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 2,
                        out.bindMemory(to: UInt8.self).baseAddress, out.count)
                }
            }
        }
        try #require(derived == Int32(kCCSuccess))
        let number = withUnsafeBytes(of: UInt32(1).littleEndian) { Data($0) }
        let mac = HMAC<SHA512>.authenticationCode(
            for: sealed + nonce + number, using: SymmetricKey(data: macKey))
        bytes.replaceSubrange(0..<page, with: salt + sealed + nonce + Data(mac))
        try bytes.write(to: fixture.file)
    }

    @Test func aCutThatFailsStillOpensTheStoreAndIsTriedAgain() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let whole = try fixture.size()
            try fixture.addPastTheEnd(randomBytes(3 * Self.page))

            let store = try fixture.openWithFailingCut()
            #expect(try fixture.size() == whole + 3 * Self.page)
            #expect(try store.vocabulary().words.contains("Drellick"))
            let take = TakeStoreTests.record()
            try store.save(take, audioData: Data([1, 2]))
            let contents = try DeleteAllTests.contents(of: store)
            try store.close()

            let again = try fixture.open()
            try Self.checkWhole(again, has: [contents])
            #expect(try again.audio(for: take.id) == Data([1, 2]))
            let pages = try again.queue.read { try Int.fetchOne($0, sql: "PRAGMA page_count") }
            #expect(try fixture.size() == (pages ?? 0) * Self.page)
        }
    }

    @Test func aGoodStoreIsOpenedByteForByteAsItWas() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let bytes = try Data(contentsOf: fixture.file)
            let contents = try fixture.contents()
            try Self.checkWhole(try fixture.open(), has: [contents])
            let isSame = try Data(contentsOf: fixture.file) == bytes
            #expect(isSame)
        }
    }

    @Test(arguments: [1, 1000, 4095, 4097, 9000])
    func onlyWhatIsPastTheLastPageIsCut(extra: Int) throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let bytes = try Data(contentsOf: fixture.file)
            let contents = try fixture.contents()
            try fixture.addPastTheEnd(randomBytes(extra))
            try Self.checkWhole(try fixture.open(), has: [contents])
            let isSame = try Data(contentsOf: fixture.file) == bytes
            #expect(isSame)
        }
    }

    struct Header: Sendable {
        let count: UInt32
        let trusted: Bool
    }

    @Test(arguments: [
        Header(count: 0, trusted: true), Header(count: 0, trusted: false),
        Header(count: 5, trusted: false),
    ])
    func aPageCountSQLiteDoesNotTrustCutsNothing(header: Header) throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let contents = try fixture.contents()
            let size = try fixture.size()
            try Self.setPageCount(header.count, trusted: header.trusted, in: fixture)
            try Self.checkWhole(try fixture.open(), has: [contents])
            #expect(try fixture.size() == size)
        }
    }

    @Test func aCountFromBeforeAnotherConnectionWroteCutsNothing() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let store = try fixture.open()
            let size = try fixture.size()
            let other = try fixture.open(sweepsAudio: false)
            _ = try DeleteAllTests.fill(other, takes: 12)
            #expect(try fixture.size() > size)
            store.cutDeletedPages { truncate($0, $1) }
            try Self.checkWhole(store, has: [try DeleteAllTests.contents(of: other)])
        }
    }

    @Test func aConnectionReadingMeanwhileKeepsEveryRow() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let size = try fixture.size()
            try fixture.addPastTheEnd(randomBytes(2 * Self.page))
            let reader = try fixture.beside()
            try reader.inTransaction(.deferred) { db in
                let before = try DeleteAllTests.contents(db)
                let store = try fixture.open()
                #expect(try fixture.size() == size)
                try Self.checkWhole(store, has: [before])
                let isSame = try DeleteAllTests.contents(db) == before
                #expect(isSame)
                return .commit
            }
        }
    }

    @Test func aConnectionWritingMeanwhileIsLeftAlone() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            try fixture.addPastTheEnd(randomBytes(2 * Self.page))
            let writer = try fixture.beside()
            var written: Contents = [:]
            try writer.inTransaction(.immediate) { db in
                try Self.rewrite(db)
                let size = try fixture.size()
                let store = try fixture.open()
                #expect(try fixture.size() == size)
                try store.close()
                written = try DeleteAllTests.contents(db)
                return .commit
            }
            try Self.checkWhole(try fixture.open(), has: [written])
        }
    }

    @Test func aStoreWithAWriteAheadLogIsNotCut() throws {
        try withTemporaryDirectory { directory in
            let fixture = try Self.filled(in: directory)
            let mode = try fixture.beside().writeWithoutTransaction {
                try String.fetchOne($0, sql: "PRAGMA journal_mode = wal")
            }
            #expect(mode == "wal")
            let contents = try fixture.contents()
            try fixture.addPastTheEnd(randomBytes(2 * Self.page))
            let size = try fixture.size()
            try Self.checkWhole(try fixture.open(), has: [contents])
            #expect(try fixture.size() == size)
        }
    }

    enum Phase: String, CaseIterable, Codable, Sendable {
        case deleting, removingAudio, writing, opening
    }

    static func rewrite(_ db: Database) throws {
        try db.execute(
            sql: """
                UPDATE takes SET rawText = rawText || rawText, finalText = 'again ' || finalText
                """)
        try db.execute(sql: "DELETE FROM meetings WHERE rowid = 2")
        try db.execute(sql: "UPDATE takes SET rawText = 'short' WHERE rowid % 2 = 0")
    }

    static func run(_ phase: Phase, on fixture: Fixture, whenReady: () -> Void) throws {
        switch phase {
        case .deleting:
            let store = try fixture.open()
            whenReady()
            try store.deleteHistory()
        case .removingAudio:
            let store = try fixture.open()
            try store.deleteHistory()
            whenReady()
            try store.removeDeletedAudio()
        case .writing:
            let store = try fixture.open(sweepsAudio: false)
            try store.queue.read { try $0.execute(sql: "PRAGMA cache_size = 5") }
            whenReady()
            try store.queue.write(rewrite)
        case .opening:
            whenReady()
            _ = try fixture.open()
        }
    }

    struct Tally: CustomStringConvertible {
        var killed = 0
        var finished = 0
        var journals = 0
        var pastTheEnd = 0
        var after = 0

        var description: String {
            "killed \(killed), finished \(finished), journal left \(journals), "
                + "pages past the end \(pastTheEnd), read back as after \(after)"
        }
    }

    @Test(arguments: Phase.allCases)
    func aProcessKilledAtAnyMomentLeavesAWholeStore(phase: Phase) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-killed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = try Self.filled(in: directory, takes: 40)
        let before = try start.contents()
        if phase == .writing || phase == .opening {
            try start.addPastTheEnd(randomBytes(20 * Self.page))
        }
        let done = try start.copy(to: directory.appending(path: "done"))
        var began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        try Self.run(phase, on: done) {
            began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        }
        let took = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - began
        let after = try done.contents()

        var tally = Tally()
        for round in 0..<Self.roundsPerPhase {
            let killed = try start.copy(to: directory.appending(path: "\(round)"))
            defer { try? FileManager.default.removeItem(at: killed.folder) }
            let result = try await #require(processExitsWith: .failure) {
                [
                    phase = phase as Phase,
                    path = killed.folder.path(percentEncoded: false) as String,
                    key = killed.key.data as Data,
                    delay = UInt64.random(in: 0...(2 * took)) as UInt64
                ] in
                let fixture = DeletedPagesTests.Fixture(
                    folder: URL(filePath: path, directoryHint: .isDirectory),
                    key: try DataKey(data: key))
                try DeletedPagesTests.run(phase, on: fixture) {
                    let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + delay
                    Thread.detachNewThread {
                        while clock_gettime_nsec_np(CLOCK_UPTIME_RAW) < end {}
                        raise(SIGKILL)
                    }
                }
                _exit(DeletedPagesTests.finished)
            }
            switch result.exitStatus {
            case ExitStatus.signal(SIGKILL): tally.killed += 1
            case .exitCode(Self.finished): tally.finished += 1
            default: Issue.record("the child ended with \(result.exitStatus)")
            }
            let journal = killed.file.path(percentEncoded: false) + "-journal"
            if FileManager.default.fileExists(atPath: journal) { tally.journals += 1 }

            let left = try killed.size()
            let store = try killed.open()
            try store.removeUnclaimedAudio()
            try Self.checkWhole(store, has: [before, after])
            let isAfter = try DeleteAllTests.contents(of: store) == after
            let pages = try store.queue.read { try Int.fetchOne($0, sql: "PRAGMA page_count") }
            let now = try killed.size()
            #expect(now == (pages ?? 0) * Self.page)
            if left > now { tally.pastTheEnd += 1 }
            if isAfter { tally.after += 1 }
            if isAfter, phase == .deleting || phase == .removingAudio {
                let words = try DeleteAllTests.decrypted(killed.file, key: killed.key)
                let isGone = !words.contains(Data(DeleteAllTests.said.utf8))
                #expect(isGone)
                #expect(try store.sealedAudioFiles().isEmpty)
            } else {
                for take in try store.takes(limit: 100) {
                    #expect(try store.audio(for: take.id) == Data(DeleteAllTests.said.utf8))
                }
            }
        }
        print("BENCH killed while \(phase): \(tally)")
    }
}
