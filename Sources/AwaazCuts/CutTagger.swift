import AwaazCore
import AwaazWriting
import Foundation
import Synchronization
import os

// ADR 0019 D1
/// The cut tagger: takes out the words a speaker corrected, restarted or repeated, and gives back the input whenever it cannot run.
public actor CutTagger: WordCutting {
    typealias Load = @Sendable (URL) throws -> WordTagger

    // ADR 0019 D13
    static let idleLimit: Duration = .seconds(300)
    static let retryAfter: Duration = .seconds(60)

    private struct Stamp: Equatable {
        let number: Int?
        let created: Date?
    }

    private enum State {
        case empty
        case loading(Task<WordTagger, any Error>)
        case loaded(WordTagger, Stamp?)
        case failed(Stamp?)
    }

    private let locate: @Sendable () -> URL?
    private let load: Load
    private let clock: any Clock<Duration>
    // ADR 0019 D8
    private let queue = DispatchQueue(label: "cut-tagger", qos: .userInitiated)
    private var state = State.empty
    private var forgetting: Task<Void, Never>?

    /// A tagger for the model folder `locate` returns, nil while the model is not installed.
    public init(locate: @escaping @Sendable () -> URL?) {
        self.init(locate: locate, load: WordTagger.load)
    }

    init(
        locate: @escaping @Sendable () -> URL?, clock: any Clock<Duration> = ContinuousClock(),
        load: @escaping Load
    ) {
        self.locate = locate
        self.clock = clock
        self.load = load
    }

    // ADR 0019 D12
    public nonisolated var isInstalled: Bool { locate() != nil }

    // ADR 0019 D13
    public func prepare() {
        guard let directory = locate() else { return }
        refresh(directory)
        if case .empty = state { _ = startLoading(from: directory) }
    }

    public func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText {
        let words = CutWords(text.text)
        guard !words.segments.isEmpty else { return .cut(text) }
        // ADR 0019 D9
        guard let directory = locate() else { return .unchanged(text, .notInstalled) }
        refresh(directory)
        let tagger: WordTagger
        switch await ready(from: directory, by: deadline) {
        case nil:
            return .unchanged(text, .loadFailed)
        case .success(let ready?)?:
            tagger = ready
        case .success(nil)?:
            Log.cuts.notice(
                "the cut model was still loading at the deadline, the take keeps every word")
            return .unchanged(text, .deadline)
        case .failure(let error)?:
            Log.cuts.error("the cut model did not load, the take keeps every word: \(error)")
            return .unchanged(text, .loadFailed)
        }
        let result = await Blocking.run(on: queue) {
            Result { try tagger.cuts(in: words, by: deadline) }
        }
        switch result {
        case .success(let cuts):
            if case .loaded = state { forget(after: Self.idleLimit) }
            let cut = text.cutting(words: cuts)
            // ADR 0019 D6
            guard SpokenCommands.commands(in: cut.text) == SpokenCommands.commands(in: text.text)
            else {
                Log.cuts.notice("the cuts would change a spoken command, the take keeps every word")
                return .unchanged(text, .changesCommands)
            }
            return .cut(cut)
        case .failure(WordTagger.Stop.deadline):
            Log.cuts.notice("the cut tagger ran past its deadline, the take keeps every word")
            return .unchanged(text, .deadline)
        case .failure(let error):
            Log.cuts.error("the cut tagger failed, the take keeps every word: \(error)")
            return .unchanged(text, .failed)
        }
    }

    // ADR 0019 D14
    /// The loaded tagger, nil inside when it is still loading at the deadline; nil when the last load failed.
    private func ready(
        from directory: URL, by deadline: ContinuousClock.Instant
    ) async -> Result<WordTagger?, any Error>? {
        switch state {
        case .failed: return nil
        case .loaded(let tagger, _): return .success(tagger)
        case .loading(let task): return await Self.first(of: task, by: deadline)
        case .empty: return await Self.first(of: startLoading(from: directory), by: deadline)
        }
    }

    private func startLoading(from directory: URL) -> Task<WordTagger, any Error> {
        let stamp = Self.stamp(of: directory)
        let task = Task { [load, queue] in
            let result = await Blocking.run(on: queue) { Result { try load(directory) } }
            self.finished(result, stamp: stamp)
            return try result.get()
        }
        state = .loading(task)
        return task
    }

    private func finished(_ result: Result<WordTagger, any Error>, stamp: Stamp?) {
        switch result {
        case .success(let tagger):
            state = .loaded(tagger, stamp)
            forget(after: Self.idleLimit)
        case .failure:
            state = .failed(stamp)
            forget(after: Self.retryAfter)
        }
    }

    // ADR 0019 D13
    private func refresh(_ directory: URL) {
        let stamp = Self.stamp(of: directory)
        switch state {
        case .loaded(_, let old) where old != stamp:
            Log.cuts.notice("the cut model changed on disk, the next take loads it again")
        case .failed(let old) where old != stamp: break
        case .empty, .loading, .loaded, .failed: return
        }
        state = .empty
        forgetting?.cancel()
    }

    // ADR 0019 D13
    private static func stamp(of directory: URL) -> Stamp? {
        guard
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: directory.path(percentEncoded: false))
        else { return nil }
        return Stamp(
            number: (attributes[.systemFileNumber] as? NSNumber)?.intValue,
            created: attributes[.creationDate] as? Date)
    }

    // ADR 0019 D13
    /// Empties the state once `delay` passes: an idle model unloads, and a failed load may be tried again.
    private func forget(after delay: Duration) {
        forgetting?.cancel()
        forgetting = Task { [clock] in
            do { try await clock.sleep(for: delay) } catch { return }
            self.expire()
        }
    }

    private func expire() {
        switch state {
        case .empty, .loading: return
        case .loaded: Log.cuts.info("the cut model was idle for five minutes and is unloaded")
        case .failed: break
        }
        state = .empty
    }

    // ADR 0019 D14
    private static func first(
        of loading: Task<WordTagger, any Error>, by deadline: ContinuousClock.Instant
    ) async -> Result<WordTagger?, any Error> {
        await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            Task { answer.give(await loading.result.map { Optional($0) }) }
            Task {
                try? await Task.sleep(until: deadline, clock: .continuous)
                answer.give(.success(nil))
            }
        }
    }

    private final class Answer: Sendable {
        typealias Waiter = CheckedContinuation<Result<WordTagger?, any Error>, Never>

        private let waiter: Mutex<Waiter?>

        init(_ continuation: Waiter) {
            waiter = Mutex(continuation)
        }

        func give(_ result: Result<WordTagger?, any Error>) {
            waiter.withLock { $0.take() }?.resume(returning: result)
        }
    }
}

extension CutTagger {
    // ADR 0019 D10
    /// The name of the cut model's folder inside the app's models folder.
    public static let folderName = "cleanup-cuts-1"

    /// The installed cut model in `models`, nil until its folder holds every file the tagger reads.
    public static func installed(in models: URL) -> URL? {
        let folder = models.appending(path: folderName, directoryHint: .isDirectory)
        let files = [CutModel.packageName, WordTagger.tokenizerName, WordTagger.runtimeName]
        let manager = FileManager.default
        let isWhole = files.allSatisfy {
            manager.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
        }
        return isWhole ? folder : nil
    }
}
