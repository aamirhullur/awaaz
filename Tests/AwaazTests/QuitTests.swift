import AppKit
import AwaazCore
import AwaazTestSupport
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0012 D73
@MainActor @Suite struct QuitTests {
    nonisolated final class HeldWrite: Sendable {
        let first = QuitTests.take("first")
        let second = QuitTests.take("second")
        private let state = Mutex((started: false, ended: false))
        private let gate = DispatchSemaphore(value: 0)

        var started: Bool { state.withLock { $0.started } }
        var ended: Bool { state.withLock { $0.ended } }

        init(in store: TakeStore) {
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                do {
                    try store.queue.write { db in
                        try TakeRow(first, createdAt: .now).insert(db)
                        state.withLock { $0.started = true }
                        if !gate.waitForRealWork() {
                            Issue.record("a held write was never released")
                        }
                        try TakeRow(second, createdAt: .now).insert(db)
                    }
                } catch {
                    Issue.record("the held write failed: \(error)")
                }
                state.withLock { $0.ended = true }
            }
        }

        func release() { gate.signal() }
    }

    nonisolated final class Probe: Sendable {
        private let state = Mutex<Bool?>(nil)

        var value: Bool? { state.withLock { $0 } }

        func set(_ value: Bool) { state.withLock { $0 = value } }
    }

    @MainActor final class World {
        let folder: URL
        let custody = InMemoryKeyCustody()
        let store: TakeStore
        let app: AppState
        let defaults = TestDefaults()
        let clock = TestClock()
        var replied: Bool?
        let closedAtReply = Probe()

        init() throws {
            folder = URL(filePath: NSTemporaryDirectory()).appending(
                path: "quit-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            store = try TakeStore(directory: folder.appending(path: "store"), custody: custody)
            app = AppState(
                offscreen: store, defaults: defaults,
                storeDirectory: folder.appending(path: "store"))
        }

        func quit() -> NSApplication.TerminateReply {
            Quit.answer({ [app, clock] in await app.quit(clock: clock) }) { [self] closed in
                if closed {
                    let store = store
                    let probe = closedAtReply
                    DispatchQueue.global(qos: .userInitiated).async {
                        probe.set(QuitTests.isClosed(store))
                    }
                }
                replied = closed
            }
        }

        func reopened() throws -> [UUID] {
            let store = try TakeStore(directory: folder.appending(path: "store"), custody: custody)
            defer { try? store.close() }
            return try store.takes(limit: 10).map(\.id)
        }

        isolated deinit {
            try? store.close()
            try? FileManager.default.removeItem(at: folder)
        }
    }

    nonisolated static func take(_ text: String) -> TakeRecord {
        TakeRecord(
            startedAt: .now, durationMs: 2000, rawText: text, finalText: text, mode: .dictate,
            appBundleID: nil, appName: nil)
    }

    nonisolated static func isClosed(_ store: TakeStore) -> Bool {
        do {
            _ = try store.takes(limit: 1)
            return false
        } catch {
            return error as? TakeStoreError == .closed
        }
    }

    @Test func aWriteInFlightAtQuitLandsWholeAndTheStoreClosesBeforeTheReply() async throws {
        let world = try World()
        let held = HeldWrite(in: world.store)
        #expect(await eventually { held.started })

        #expect(world.quit() == .terminateLater)
        #expect(await eventually { world.replied != nil || world.clock.sleeping == 1 })
        #expect(world.replied == nil, "quit replied while a write was in flight")
        #expect(!held.ended)

        held.release()
        #expect(await eventually { world.replied != nil })
        #expect(world.replied == true)
        #expect(await eventually { world.closedAtReply.value != nil })
        #expect(world.closedAtReply.value == true, "the store was still open when quit replied")
        #expect(Set(try world.reopened()) == [held.first.id, held.second.id])
    }

    @Test func aWriteAfterQuitDoesNotStartAndLeavesNoAudio() async throws {
        let world = try World()
        #expect(world.quit() == .terminateLater)
        #expect(await eventually { world.replied != nil })
        #expect(world.replied == true)
        #expect(await eventually { world.closedAtReply.value != nil })
        #expect(world.closedAtReply.value == true)

        let late = Self.take("late")
        #expect(throws: TakeStoreError.closed) {
            try world.store.save(late, audioData: Data([1, 2]))
        }
        let audio = world.store.directory.appending(path: TakeStore.audioPath(for: late.id))
        #expect(!FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)))
        #expect(try world.reopened().isEmpty)
    }

    @Test func aWriteThatOutlastsTheBoundRepliesNotClosed() async throws {
        let world = try World()
        let held = HeldWrite(in: world.store)
        #expect(await eventually { held.started })

        #expect(world.quit() == .terminateLater)
        #expect(await eventually { world.replied != nil || world.clock.sleeping == 1 })
        await world.clock.advance(by: Quit.storeClose)
        #expect(await eventually { world.replied != nil })
        #expect(world.replied == false)

        held.release()
        #expect(await eventually { held.ended })
        #expect(await eventually { Self.isClosed(world.store) })
        #expect(Set(try world.reopened()) == [held.first.id, held.second.id])
    }

    @Test func withNoQuitTheAppTerminatesNow() {
        let answer = Quit.answer(nil) { _ in Issue.record("replied without a quit") }
        #expect(answer == .terminateNow)
    }
}
