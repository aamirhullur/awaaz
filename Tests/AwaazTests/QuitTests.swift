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
    nonisolated struct Unreleased: Error {}
    nonisolated struct Abandoned: Error {}

    nonisolated final class HeldWrite: Sendable {
        let first = QuitTests.take("first")
        let second = QuitTests.take("second")
        private let gate = DispatchSemaphore(value: 0)
        private let commits = Mutex(true)
        private let starts: AsyncStream<Void>
        private let ends: AsyncStream<String?>

        init(in store: TakeStore) {
            let (starts, starting) = AsyncStream<Void>.makeStream()
            let (ends, ending) = AsyncStream<String?>.makeStream()
            self.starts = starts
            self.ends = ends
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                var failure: String?
                do {
                    try store.queue.write { db in
                        try TakeRow(first, createdAt: .now).insert(db)
                        starting.finish()
                        guard gate.waitForRealWork() else { throw Unreleased() }
                        guard commits.withLock({ $0 }) else { throw Abandoned() }
                        try TakeRow(second, createdAt: .now).insert(db)
                    }
                } catch {
                    failure = "the held write failed: \(error)"
                }
                starting.finish()
                ending.yield(failure)
                ending.finish()
            }
        }

        func started() async {
            for await _ in starts {}
        }

        func release() { gate.signal() }

        func abandon() {
            commits.withLock { $0 = false }
            gate.signal()
        }

        func failure() async -> String? {
            for await failure in ends { return failure }
            return "the held write never reported"
        }
    }

    nonisolated struct Answer: Sendable, Equatable {
        let closed: Bool
        let storeClosed: Bool?
    }

    @MainActor final class World {
        let folder: URL
        let custody = InMemoryKeyCustody()
        let store: TakeStore
        let app: AppState
        let defaults = TestDefaults()
        let clock = TestClock()
        let leftovers: Leftovers
        var replied: Bool?
        private let answers: AsyncStream<Answer>
        private let answering: AsyncStream<Answer>.Continuation

        init() throws {
            folder = URL(filePath: NSTemporaryDirectory()).appending(
                path: "quit-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: custody)
            self.store = store
            let app = AppState(
                offscreen: store, defaults: defaults,
                storeDirectory: folder.appending(path: "store"))
            self.app = app
            leftovers = Leftovers(app, app.coordinator, store)
            let made = AsyncStream<Answer>.makeStream()
            answers = made.stream
            answering = made.continuation
        }

        // ADR 0013 D434
        static func run(_ body: (World) async throws -> Void) async throws {
            let leftovers: Leftovers
            do {
                let world = try World()
                defer { world.clock.stop() }
                leftovers = world.leftovers
                try await body(world)
            }
            #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
        }

        func quit() -> NSApplication.TerminateReply {
            Quit.answer({ [app, clock] in await app.quit(clock: clock) }) { [self] closed in
                replied = closed
                guard closed else {
                    answering.yield(Answer(closed: false, storeClosed: nil))
                    return
                }
                let store = store
                let answering = answering
                DispatchQueue.global(qos: .userInitiated).async {
                    answering.yield(Answer(closed: true, storeClosed: QuitTests.isClosed(store)))
                }
            }
        }

        func answer() async -> Answer? {
            for await answer in answers { return answer }
            return nil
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
        try await World.run { world in
            let held = HeldWrite(in: world.store)
            await held.started()

            #expect(world.quit() == .terminateLater)
            #expect(await eventually { world.replied != nil || world.clock.sleeping == 1 })
            #expect(world.replied == nil, "quit replied while a write was in flight")

            held.release()
            let failure = await held.failure()
            #expect(failure == nil)
            #expect(await eventually { world.replied != nil })
            let answer = await world.answer()
            #expect(
                answer == Answer(closed: true, storeClosed: true), "the store was open at the reply"
            )
            let reopened = try world.reopened()
            #expect(Set(reopened) == [held.first.id, held.second.id])
        }
    }

    @Test func aWriteAfterQuitDoesNotStartAndLeavesNoAudio() async throws {
        try await World.run { world in
            #expect(world.quit() == .terminateLater)
            #expect(await eventually { world.replied != nil })
            let answer = await world.answer()
            #expect(answer == Answer(closed: true, storeClosed: true))

            let late = Self.take("late")
            #expect(throws: TakeStoreError.closed) {
                try world.store.save(late, audioData: Data([1, 2]))
            }
            let audio = world.store.directory.appending(path: TakeStore.audioPath(for: late.id))
            #expect(!FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)))
            let reopened = try world.reopened()
            #expect(reopened.isEmpty)
        }
    }

    @Test func aWriteThatOutlastsTheBoundRepliesNotClosedAndLeavesNoRows() async throws {
        try await World.run { world in
            let held = HeldWrite(in: world.store)
            await held.started()

            #expect(world.quit() == .terminateLater)
            #expect(await eventually { world.replied != nil || world.clock.sleeping == 1 })
            await world.clock.advance(by: Quit.storeClose)
            #expect(await eventually { world.replied != nil })
            let answer = await world.answer()
            held.abandon()
            let failure = await held.failure()
            try #require(answer == Answer(closed: false, storeClosed: nil))

            #expect(failure != nil, "the held write committed after quit gave up on it")
            #expect(await eventually { Self.isClosed(world.store) })
            #expect(try world.reopened().isEmpty, "a write cut off at quit left rows behind")
        }
    }

    @Test func withNoQuitTheAppTerminatesNow() {
        let answer = Quit.answer(nil) { _ in Issue.record("replied without a quit") }
        #expect(answer == .terminateNow)
    }
}
