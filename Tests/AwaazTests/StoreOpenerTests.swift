import Foundation
import Testing

@testable import Awaaz

@Suite struct StoreOpenerTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-app-tests-\(UUID().uuidString)")

    func removeRoot() {
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ name: String, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("plaintext audio".utf8).write(to: directory.appending(path: name))
    }

    func names(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path()))
    }

    func permissions(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(
            atPath: url.path(percentEncoded: false))
        return try #require(attributes[.posixPermissions] as? Int)
    }

    @Test func theScratchFolderLivesInTheStoreDirectory() {
        let store = URL(filePath: "/tmp/store")
        #expect(StoreOpener.scratchDirectory(in: store) == store.appending(path: "tmp"))
    }

    @Test func prepareCreatesAnOwnerOnlyScratchFolder() throws {
        defer { removeRoot() }
        let store = root.appending(path: "Awaaz")
        #expect(try StoreOpener.prepare(store, emptyingScratch: true) == 0)
        let scratch = StoreOpener.scratchDirectory(in: store)
        #expect(try permissions(of: scratch) == 0o700)
        #expect(try names(in: scratch).isEmpty)
    }

    @Test(arguments: [false, true])
    func prepareMakesTheStoreDirectoryOwnerOnly(existing: Bool) throws {
        defer { removeRoot() }
        let store = root.appending(path: "Awaaz")
        if existing {
            try FileManager.default.createDirectory(
                at: store, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o755])
            #expect(try permissions(of: store) == 0o755)
        }
        _ = try StoreOpener.prepare(store, emptyingScratch: true)
        #expect(try permissions(of: store) == 0o700)
    }

    @Test func prepareEmptiesLeftoversFromACrash() throws {
        defer { removeRoot() }
        let store = root.appending(path: "Awaaz")
        let scratch = StoreOpener.scratchDirectory(in: store)
        try write("\(UUID().uuidString).m4a", in: scratch)
        try write("replay-\(UUID().uuidString).m4a", in: scratch)
        try write("awaaz.sqlite", in: store)
        #expect(try StoreOpener.prepare(store, emptyingScratch: true) == 2)
        #expect(try names(in: scratch).isEmpty)
        #expect(try permissions(of: scratch) == 0o700)
        #expect(try names(in: store) == ["awaaz.sqlite", "tmp"])
    }

    @Test func prepareWithoutEmptyingKeepsARecordingInFlight() throws {
        defer { removeRoot() }
        let store = root.appending(path: "Awaaz")
        let scratch = StoreOpener.scratchDirectory(in: store)
        let recording = "\(UUID().uuidString).m4a"
        try write(recording, in: scratch)
        #expect(try StoreOpener.prepare(store, emptyingScratch: false) == 0)
        #expect(try names(in: scratch) == [recording])
        #expect(try permissions(of: scratch) == 0o700)
    }

    @Test func theLegacySweepRemovesOnlyOldRecordings() throws {
        defer { removeRoot() }
        let take = "awaaz-\(UUID().uuidString).m4a"
        let replay = "awaaz-replay-\(UUID().uuidString).m4a"
        let restore = "awaaz-restore-\(UUID().uuidString).m4a"
        let kept = ["other.m4a", "awaaz-notes.txt", "awaaz-store-tests"]
        for name in [take, replay, restore] + kept {
            try write(name, in: root)
        }
        #expect(StoreOpener.sweepLegacyRecordings(in: root) == 3)
        #expect(try names(in: root) == Set(kept))
        #expect(StoreOpener.sweepLegacyRecordings(in: root) == 0)
    }

    @Test func theLegacySweepToleratesAMissingFolder() {
        #expect(StoreOpener.sweepLegacyRecordings(in: root.appending(path: "missing")) == 0)
    }
}
