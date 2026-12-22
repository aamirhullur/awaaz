import AwaazWriting
import Dispatch
import Foundation
import os

// ADR 0020 D3
/// The writer's model on this Mac: loaded when needed, one answer at a time, let go when unused.
public actor WriterModel {
    typealias Load = @Sendable (URL) throws -> any WriterEngine

    // ADR 0020 D4
    static let keptFor: Duration = .seconds(60)

    private enum LetGo: String {
        case unused
        case memoryPressure = "memory pressure"
        case failed = "a failed answer"
    }

    private nonisolated let queue = DispatchSerialQueue(
        label: "com.razah.awaaz.writer", qos: .userInitiated)
    private let locate: @Sendable () -> URL?
    private let load: Load
    private let clock: any Clock<Duration>
    private let pressure: @Sendable () -> AsyncStream<Void>
    private var engine: (any WriterEngine)?
    private var unused: Task<Void, Never>?
    private var pressed: Task<Void, Never>?

    /// The queue every call runs on, so the model's work never holds a thread others share.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// A writer on the file `locate` finds, looked up again at each load and nil when absent.
    public init(locate: @escaping @Sendable () -> URL?) {
        self.init(locate: locate, load: { try LlamaEngine(file: $0) })
    }

    init(
        locate: @escaping @Sendable () -> URL?, load: @escaping Load,
        clock: any Clock<Duration> = ContinuousClock(),
        pressure: @escaping @Sendable () -> AsyncStream<Void> = { MemoryPressure.warnings() }
    ) {
        self.locate = locate
        self.load = load
        self.clock = clock
        self.pressure = pressure
    }

    deinit {
        unused?.cancel()
        pressed?.cancel()
    }

    /// Loads the model ahead of an answer, so the answer does not wait for the load.
    public func prepare() throws {
        defer { keepForNow() }
        _ = try loaded()
    }

    /// Answers `prompt` in at most `limit` tokens, handing each new bit of text to `onText`.
    public func answer(
        _ prompt: WriterPrompt, upTo limit: Int, onText: @Sendable (String) -> Void = { _ in }
    ) throws -> ModelAnswer {
        try Task.checkCancellation()
        defer { keepForNow() }
        let engine = try loaded()
        do {
            return try engine.answer(prompt.pieces, upTo: limit, onText: onText)
        } catch WriterModelError.stopped(let code) {
            // ADR 0020 D12
            letGo(.failed)
            throw WriterModelError.stopped(code: code)
        }
    }

    private func loaded() throws -> any WriterEngine {
        if let engine { return engine }
        guard let file = locate() else { throw WriterModelError.noModel }
        let started = ContinuousClock.now
        let engine = try load(file)
        self.engine = engine
        let warnings = pressure()
        pressed = Task { [weak self] in
            for await _ in warnings { await self?.letGo(.memoryPressure) }
        }
        let took = Int((ContinuousClock.now - started) / .milliseconds(1))
        Log.writer.notice("loaded the writer model in \(took, privacy: .public) ms")
        return engine
    }

    // ADR 0020 D4
    private func keepForNow() {
        unused?.cancel()
        guard engine != nil else { return }
        unused = Task { [weak self, clock] in
            guard (try? await clock.sleep(for: Self.keptFor)) != nil else { return }
            await self?.letGoIfUnused()
        }
    }

    private func letGoIfUnused() {
        if !Task.isCancelled { letGo(.unused) }
    }

    private func letGo(_ why: LetGo) {
        guard engine != nil else { return }
        engine = nil
        unused?.cancel()
        pressed?.cancel()
        Log.writer.notice("let the writer model go: \(why.rawValue, privacy: .public)")
    }
}
