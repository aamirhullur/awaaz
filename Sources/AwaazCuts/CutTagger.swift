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

    private struct Loaded {
        let tagger: WordTagger
        let stamp: Stamp?
    }

    private struct Failure {
        let stamp: Stamp?
    }

    private let locate: @Sendable () -> URL?
    private let load: Load
    private let clock: any Clock<Duration>
    // ADR 0019 D8
    private let queue = DispatchQueue(label: "cut-tagger", qos: .userInitiated)
    private var loaded: Loaded?
    private var loading: Task<WordTagger, any Error>?
    private var failure: Failure?
    private var unloading: Task<Void, Never>?
    private var retrying: Task<Void, Never>?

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
        guard loaded == nil, failure == nil else { return }
        _ = startLoading(from: directory)
    }

    public func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText {
        let words = CutWords(text.text)
        guard !words.segments.isEmpty else { return .cut(text) }
        // ADR 0019 D9
        guard let directory = locate() else { return .unchanged(text, .notInstalled) }
        refresh(directory)
        guard failure == nil else { return .unchanged(text, .loadFailed) }
        let tagger: WordTagger
        switch await ready(from: directory, by: deadline) {
        case .success(let ready?):
            tagger = ready
        case .success(nil):
            Log.cuts.notice(
                "the cut model was still loading at the deadline, the take keeps every word")
            return .unchanged(text, .deadline)
        case .failure(let error):
            Log.cuts.error("the cut model did not load, the take keeps every word: \(error)")
            return .unchanged(text, .loadFailed)
        }
        let result = await Blocking.run(on: queue) {
            Result { try tagger.cuts(in: words, by: deadline) }
        }
        switch result {
        case .success(let cuts):
            stayLoaded()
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
    private func ready(
        from directory: URL, by deadline: ContinuousClock.Instant
    ) async -> Result<WordTagger?, any Error> {
        if let loaded { return .success(loaded.tagger) }
        return await Self.first(of: startLoading(from: directory), by: deadline)
    }

    private func startLoading(from directory: URL) -> Task<WordTagger, any Error> {
        if let loading { return loading }
        let stamp = Self.stamp(of: directory)
        let task = Task { [load, queue] in
            let result = await Blocking.run(on: queue) { Result { try load(directory) } }
            self.finished(result, stamp: stamp)
            return try result.get()
        }
        loading = task
        return task
    }

    private func finished(_ result: Result<WordTagger, any Error>, stamp: Stamp?) {
        loading = nil
        switch result {
        case .success(let fresh):
            loaded = Loaded(tagger: fresh, stamp: stamp)
            stayLoaded()
        case .failure:
            failure = Failure(stamp: stamp)
            retryLater()
        }
    }

    // ADR 0019 D13
    private func refresh(_ directory: URL) {
        let stamp = Self.stamp(of: directory)
        if let loaded, loaded.stamp != stamp {
            self.loaded = nil
            Log.cuts.notice("the cut model changed on disk, the next take loads it again")
        }
        if let failure, failure.stamp != stamp {
            self.failure = nil
            retrying?.cancel()
        }
    }

    private func retryLater() {
        retrying?.cancel()
        retrying = Task { [clock] in
            do { try await clock.sleep(for: Self.retryAfter) } catch { return }
            self.failure = nil
        }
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
    private func stayLoaded() {
        unloading?.cancel()
        unloading = Task { [clock] in
            do { try await clock.sleep(for: Self.idleLimit) } catch { return }
            self.unload()
        }
    }

    private func unload() {
        guard loaded != nil else { return }
        loaded = nil
        Log.cuts.info("the cut model was idle for five minutes and is unloaded")
    }

    // ADR 0019 D14
    private static func first(
        of loading: Task<WordTagger, any Error>, by deadline: ContinuousClock.Instant
    ) async -> Result<WordTagger?, any Error> {
        let answer = Answer()
        return await withCheckedContinuation { continuation in
            answer.hold(continuation)
            Task {
                let result = await loading.result
                answer.give(result.map { Optional($0) })
            }
            Task {
                try? await Task.sleep(until: deadline, clock: .continuous)
                answer.give(.success(nil))
            }
        }
    }

    private final class Answer: Sendable {
        typealias Waiter = CheckedContinuation<Result<WordTagger?, any Error>, Never>

        private let waiter = Mutex<Waiter?>(nil)

        func hold(_ continuation: Waiter) {
            waiter.withLock { $0 = continuation }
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
        let files = [CutModel.packageName, CutModel.tokenizerName, CutModel.runtimeName]
        let manager = FileManager.default
        guard
            files.allSatisfy({
                manager.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
            })
        else { return nil }
        return folder
    }
}
