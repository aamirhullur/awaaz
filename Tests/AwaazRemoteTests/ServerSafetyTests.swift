import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite struct ServerSafetyTests {
        let fileManager = FileManager.default

        func server(in folder: String) -> RemoteServer<FakeHearing> {
            RemoteServer(path: folder + "/" + SocketPlace.fileName, hearing: FakeHearing())
        }

        @Test(arguments: ["remote.sock", "remote.sock.new"])
        func aRegularFileInTheWayIsKeptAndRefused(name: String) throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            let file = folder + "/" + name
            try Data("keep me".utf8).write(to: URL(filePath: file))
            let server = server(in: folder)
            #expect(throws: RemoteError.occupied(file)) { try server.start() }
            #expect(try Data(contentsOf: URL(filePath: file)) == Data("keep me".utf8))
            server.stop()
            #expect(fileManager.fileExists(atPath: file))
        }

        @Test func aSymlinkInTheWayIsKeptAndRefused() throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            let target = folder + "/target"
            try Data("keep me".utf8).write(to: URL(filePath: target))
            let link = folder + "/" + SocketPlace.fileName
            try fileManager.createSymbolicLink(atPath: link, withDestinationPath: target)
            #expect(throws: RemoteError.occupied(link)) { try server(in: folder).start() }
            #expect(try fileManager.destinationOfSymbolicLink(atPath: link) == target)
        }

        @Test func aLockFileThatIsASymlinkIsNotFollowed() throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            let target = folder + "/target"
            let lock = folder + "/" + SocketPlace.fileName + ".lock"
            try fileManager.createSymbolicLink(atPath: lock, withDestinationPath: target)
            #expect(throws: RemoteError.occupied(lock)) { try server(in: folder).start() }
            #expect(!fileManager.fileExists(atPath: target))
        }

        @Test(arguments: [0o750, 0o705, 0o777])
        func aFolderOthersCanReachIsRefused(mode: Int) throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            #expect(chmod(folder, mode_t(mode)) == 0)
            #expect(throws: RemoteError.unsafeFolder(folder)) { try server(in: folder).start() }
            #expect(!fileManager.fileExists(atPath: folder + "/" + SocketPlace.fileName + ".lock"))
        }

        @Test func aFolderThatIsASymlinkIsRefused() throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            let link = folder + "/link"
            try fileManager.createSymbolicLink(atPath: link, withDestinationPath: folder)
            #expect(throws: RemoteError.unsafeFolder(link)) { try server(in: link).start() }
        }

        @Test func aMissingFolderIsRefused() throws {
            let folder = try Rig.makeFolder()
            defer { try? fileManager.removeItem(atPath: folder) }
            let missing = folder + "/missing"
            #expect(throws: RemoteError.unsafeFolder(missing)) { try server(in: missing).start() }
        }

        @Test func aClientThatStopsReadingIsClosedAndItsRequestCancelled() async throws {
            let rig = try Rig(outboxLimit: 16 * 1024)
            let fd = try Posix.streamSocket()
            defer { close(fd) }
            try Posix.connect(fd, to: rig.path)
            let line = Wire.line(.transcribe(TranscribeRequest(live: true)))
            let null = open("/dev/null", O_RDONLY)
            defer { close(null) }
            #expect(LineSocket.send(line[...], file: null, on: fd) == line.count)
            let call = try #require(await rig.nextCall())
            let big = TranscriptUpdate(
                committed: String(repeating: "word ", count: 1000), tentative: "")
            for _ in 0..<200 { call.steps.yield(.update(big)) }
            #expect(await call.ending.first() == .failed(.cancelled))
        }

        @Test func aClientThatStopsTakingEventsIsClosedAndThrows() async throws {
            let rig = try Rig()
            let connection = Connection(try RemoteClient(path: rig.path, eventLimit: 4))
            connection.transcribe(TranscribeRequest(live: true))
            let call = try #require(await rig.nextCall())
            let update = TranscriptUpdate(committed: "Hello", tentative: "")
            for _ in 0..<50 { call.steps.yield(.update(update)) }
            #expect(await call.ending.first() == .failed(.cancelled))
            for _ in 0..<4 { #expect(try await connection.next() == .update(update)) }
            await #expect(throws: RemoteError.tooManyEvents) { try await connection.next() }
        }
    }
}
