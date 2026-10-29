import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

/// The store folder made owner only, in a temporary folder: nothing here touches a real one.
@Suite struct FolderLockTests {
    func write(_ name: String, in directory: URL, mode: Int) throws -> URL {
        let url = directory.appending(path: name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sealed".utf8).write(to: url)
        try FileManager.default.setAttributes(
            [.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
        return url
    }

    func loosen(_ url: URL, to mode: Int) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
    }

    @Test func tightensALooseFolderAndEverythingInIt() throws {
        try withTemporaryDirectory { directory in
            let store = directory.appending(path: "Awaaz")
            let database = try write("awaaz.sqlite", in: store, mode: 0o644)
            let wal = try write("awaaz.sqlite-wal", in: store, mode: 0o666)
            let audio = try write("takes/one.m4a.enc", in: store, mode: 0o644)
            let key = try write("data.key.sealed", in: store, mode: 0o600)
            let takes = store.appending(path: "takes")
            try loosen(takes, to: 0o755)
            try loosen(store, to: 0o777)

            #expect(FolderLock.apply(to: store) == 5)
            #expect(try posixPermissions(of: store) == 0o700)
            #expect(try posixPermissions(of: takes) == 0o700)
            for file in [database, wal, audio, key] {
                #expect(try posixPermissions(of: file) == 0o600)
            }
            #expect(FolderLock.apply(to: store) == 0)
        }
    }

    /// A file locked tighter than 0600 is set to 0600, which the database needs to be written.
    @Test func setsTheExactModes() throws {
        try withTemporaryDirectory { directory in
            let store = directory.appending(path: "Awaaz")
            let readOnly = try write("awaaz.sqlite", in: store, mode: 0o400)
            try loosen(store, to: 0o700)
            #expect(FolderLock.apply(to: store) == 1)
            #expect(try posixPermissions(of: readOnly) == 0o600)
        }
    }

    /// A link in the folder is skipped, so what it points to outside keeps its mode.
    @Test func neverFollowsALink() throws {
        try withTemporaryDirectory { directory in
            let store = directory.appending(path: "Awaaz")
            try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
            let outside = try write("outside/shared.txt", in: directory, mode: 0o644)
            let outsideFolder = outside.deletingLastPathComponent()
            try loosen(outsideFolder, to: 0o755)
            try FileManager.default.createSymbolicLink(
                at: store.appending(path: "shared.txt"), withDestinationURL: outside)
            try FileManager.default.createSymbolicLink(
                at: store.appending(path: "outside"), withDestinationURL: outsideFolder)
            FolderLock.apply(to: store)
            #expect(try posixPermissions(of: outside) == 0o644)
            #expect(try posixPermissions(of: outsideFolder) == 0o755)
        }
    }

    @Test func aMissingFolderChangesNothing() throws {
        try withTemporaryDirectory { directory in
            #expect(FolderLock.apply(to: directory.appending(path: "missing")) == 0)
        }
    }

    /// Opening a store an older build left readable by others puts it right, and a take's
    /// sealed audio is owner only from the start.
    @Test func openingAStoreLocksIt() throws {
        try withTemporaryDirectory { directory in
            let root = directory.appending(path: "store")
            let key = DataKey.random()
            do {
                let store = try TakeStore(directory: root, custody: InMemoryKeyCustody(key: key))
                try store.save(TakeStoreTests.record(), audioData: randomBytes(100))
            }
            let database = root.appending(path: TakeStore.databaseName)
            let takes = root.appending(path: TakeStore.takesDirectoryName)
            #expect(try posixPermissions(of: database) == 0o600)
            let sealed = try FileManager.default.contentsOfDirectory(
                at: takes, includingPropertiesForKeys: nil)
            #expect(sealed.count == 1)
            for file in sealed {
                #expect(try posixPermissions(of: file) == 0o600)
            }

            try loosen(database, to: 0o644)
            try loosen(takes, to: 0o755)
            try loosen(root, to: 0o755)
            _ = try TakeStore(directory: root, custody: InMemoryKeyCustody(key: key))
            #expect(try posixPermissions(of: root) == 0o700)
            #expect(try posixPermissions(of: takes) == 0o700)
            #expect(try posixPermissions(of: database) == 0o600)
        }
    }
}
