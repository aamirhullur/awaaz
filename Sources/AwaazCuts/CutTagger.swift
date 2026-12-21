import AwaazCore
import AwaazWriting
import Foundation
import os

// ADR 0019 D1
/// The cut tagger: takes out the words a speaker corrected, restarted or repeated, and gives back the input whenever it cannot run.
public actor CutTagger: WordCutting {
    typealias Load = @Sendable (URL) throws -> WordTagger

    private let locate: @Sendable () -> URL?
    private let load: Load
    // ADR 0019 D8
    private let queue = DispatchQueue(label: "cut-tagger", qos: .userInitiated)
    private var tagger: WordTagger?
    private var loading: Task<WordTagger, any Error>?

    /// A tagger for the model folder `locate` returns, nil while the model is not installed.
    public init(locate: @escaping @Sendable () -> URL?) {
        self.init(locate: locate, load: WordTagger.load)
    }

    init(locate: @escaping @Sendable () -> URL?, load: @escaping Load) {
        self.locate = locate
        self.load = load
    }

    /// Loads the model now, so the first take does not wait for it.
    public func prepare() async {
        guard let directory = locate() else { return }
        _ = try? await loaded(from: directory)
    }

    public func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText {
        let words = CutWords(text.text)
        guard !words.segments.isEmpty else { return .cut(text) }
        // ADR 0019 D9
        guard let directory = locate() else { return .unchanged(text, .notInstalled) }
        let tagger: WordTagger
        do {
            tagger = try await loaded(from: directory)
        } catch {
            Log.cuts.error("the cut model did not load, the take keeps every word: \(error)")
            return .unchanged(text, .loadFailed)
        }
        let result = await Blocking.run(on: queue) {
            Result { try tagger.cuts(in: words, by: deadline) }
        }
        switch result {
        case .success(let cuts):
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

    private func loaded(from directory: URL) async throws -> WordTagger {
        if let tagger { return tagger }
        if let loading { return try await loading.value }
        let task = Task { [load, queue] in
            try await Blocking.run(on: queue) { try load(directory) }
        }
        loading = task
        defer { loading = nil }
        let fresh = try await task.value
        tagger = fresh
        return fresh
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
