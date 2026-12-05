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

        func rawConnection(to rig: Rig, live: Bool) throws -> Int32 {
            let fd = try Posix.streamSocket()
            try Posix.connect(fd, to: rig.path)
            let line = Wire.line(.transcribe(TranscribeRequest(live: live)))
            let null = open("/dev/null", O_RDONLY)
            defer { close(null) }
            #expect(LineSocket.send(line[...], file: null, on: fd) == line.count)
            return fd
        }

        static func events(from fd: Int32) -> [Event] {
            var buffer = LineBuffer(limit: LineSocket.eventLineLimit)
            var events: [Event] = []
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let count = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
                guard count > 0 else { return events }
                for case .text(let line) in buffer.append(chunk[..<count]) {
                    guard case .success(let event) = Wire.event(from: line) else { return events }
                    events.append(event)
                    if case .finished = event { return events }
                }
            }
        }

        @Test func aClientThatStopsReadingIsClosedAndItsRequestCancelled() async throws {
            let rig = try Rig(outboxLimit: 16 * 1024)
            let fd = try rawConnection(to: rig, live: false)
            defer { close(fd) }
            let call = try #require(await rig.nextCall())
            let flood = [UInt8](repeating: UInt8(ascii: "\n"), count: 64 * 1024)
            _ = flood.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            #expect(await call.ending.first() == .failed(.cancelled))
        }

        @Test func aSlowLiveReaderGetsFewUpdatesAndTheEnd() async throws {
            let rig = try Rig(outboxLimit: 16 * 1024)
            let fd = try rawConnection(to: rig, live: true)
            defer { close(fd) }
            let call = try #require(await rig.nextCall())
            let texts = (0..<200).map { String(repeating: "word ", count: 1000) + "\($0)" }
            for text in texts { call.steps.yield(.update(TranscriptUpdate(text: text))) }
            let transcript = Transcript(text: texts[199], heard: .seconds(1), engine: .parakeet)
            call.steps.yield(.finish(transcript))
            #expect(await call.ending.first() == .finished)
            let events = await Task.detached { Self.events(from: fd) }.value
            #expect(events.last == .finished(transcript))
            #expect(events.dropLast().allSatisfy { if case .update = $0 { true } else { false } })
            #expect(events.count < 100)
        }

        @Test func theEndFitsBehindAPartlySentUpdateAndTheNewestOne() async throws {
            let rig = try Rig(outboxLimit: 256 * 1024)
            let fd = try rawConnection(to: rig, live: true)
            defer { close(fd) }
            let call = try #require(await rig.nextCall())
            let text = String(repeating: "word ", count: 20_000)
            for _ in 0..<100 { call.steps.yield(.update(TranscriptUpdate(text: text))) }
            let transcript = Transcript(text: text, heard: .seconds(1), engine: .parakeet)
            call.steps.yield(.finish(transcript))
            #expect(await call.ending.first() == .finished)
            let events = await Task.detached { Self.events(from: fd) }.value
            #expect(events.last == .finished(transcript))
        }

        @Test(arguments: [30_000, 600_000])
        func aTranscriptLongerThanARequestLineReachesTheClient(words: Int) async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.transcribe()
            let call = try #require(await rig.nextCall())
            let long = Transcript(
                text: String(repeating: "word ", count: words), heard: .seconds(7_200),
                engine: .parakeet)
            call.steps.yield(.finish(long))
            #expect(try await connection.next() == .finished(long))
        }

        @Test func aClientThatStopsTakingEventsHoldsItsReadsAndLosesNone() async throws {
            let rig = try Rig()
            let connection = Connection(try RemoteClient(path: rig.path, heldEvents: 4))
            connection.transcribe(TranscribeRequest(live: true))
            let call = try #require(await rig.nextCall())
            let update = TranscriptUpdate(text: "Hello")
            let heard = Transcript(text: "Hello there.", heard: .seconds(3), engine: .parakeet)
            for _ in 0..<50 { call.steps.yield(.update(update)) }
            call.steps.yield(.finish(heard))
            #expect(await call.ending.first() == .finished)
            var events: [Event] = []
            while let event = try await connection.next() {
                events.append(event)
                if case .finished = event { break }
            }
            #expect(events.last == .finished(heard))
            #expect(events.count >= 2)
            #expect(events.dropLast().allSatisfy { $0 == .update(update) })
        }
    }
}
