import AwaazParakeet
import Foundation
import Observation
import os

/// The English model's download, for onboarding and Settings, Models: nothing to do in a build
/// that carries it, else its progress, the model's first load, ready, or failed with a retry.
/// Started at onboarding's welcome step, so it runs while the person grants permissions, or at
/// launch once onboarding is done. `installed` hands the unpacked model to the app, which says
/// when it has loaded.
@Observable
final class EnglishDownload {
    enum Phase: Equatable {
        /// The bundle carries the model, or the build has none: nothing to show.
        case notNeeded
        /// Not started yet.
        case waiting
        /// The share downloaded, 0 to 1.
        case downloading(Double)
        /// Checked, unpacked or loading for the first time.
        case preparing
        case ready
        /// Why it stopped, in a short sentence.
        case failed(String)
    }

    private(set) var phase: Phase
    /// The archive's size, for the copy.
    let byteCount: Int64
    /// Hands the unpacked model to the app; set by `AppState`.
    @ObservationIgnored var installed: (URL) -> Void = { _ in }
    @ObservationIgnored private let downloader: ModelDownloader?
    /// The unpacked model, kept so a retry after a failed load loads it again.
    @ObservationIgnored private var unpacked: URL?
    @ObservationIgnored private var watching = false

    /// The download for a build whose model is at `location`, made to download when `downloads`.
    init(location: ModelLocation, downloads: Bool, downloader: @autoclosure () -> ModelDownloader) {
        byteCount = ModelArchive.english.byteCount
        switch location {
        case .bundled:
            phase = .notNeeded
            self.downloader = nil
        case .downloaded:
            phase = downloads ? .ready : .notNeeded
            self.downloader = nil
        case .missing:
            phase = downloads ? .waiting : .notNeeded
            self.downloader = downloads ? downloader() : nil
        }
    }

    /// A download with nothing behind it, showing `phase`, for the offscreen UI tests.
    init(showing phase: Phase) {
        self.phase = phase
        byteCount = ModelArchive.english.byteCount
        downloader = nil
    }

    /// Whether this build gets its model by download, so the UI shows where it is.
    var downloads: Bool { phase != .notNeeded }

    /// Starts the download, or tries again after a failure; nothing once it runs or is done.
    func start() {
        switch phase {
        case .waiting, .failed: break
        case .notNeeded, .downloading, .preparing, .ready: return
        }
        if let unpacked {
            phase = .preparing
            installed(unpacked)
            return
        }
        guard let downloader else { return }
        watch(downloader)
        Task { await downloader.start() }
    }

    /// The model loaded: English takes use it from now on.
    func loaded() {
        phase = .ready
    }

    /// The model was downloaded but did not load.
    func loadFailed() {
        phase = .failed("The model did not load.")
    }

    private func watch(_ downloader: ModelDownloader) {
        guard !watching else { return }
        watching = true
        Task { [weak self] in
            for await state in await downloader.updates() {
                guard let self else { return }
                apply(state)
            }
        }
    }

    private func apply(_ state: ModelDownloader.State) {
        switch state {
        case .idle:
            break
        case .downloading(let fraction):
            phase = .downloading(fraction)
        case .verifying, .unpacking:
            phase = .preparing
        case .ready(let directory):
            Logger.app.notice("English model downloaded, loading it")
            unpacked = directory
            phase = .preparing
            installed(directory)
        case .failed(let failure):
            phase = .failed(Self.message(for: failure))
        }
    }

    /// A short sentence for why the download stopped.
    static func message(for failure: ModelDownloader.Failure) -> String {
        switch failure {
        case .offline: "No connection. Try again when you are online."
        case .interrupted: "The connection dropped."
        case .damaged: "The download was damaged."
        case .server(let status): "The server answered \(status)."
        case .disk(let reason): reason
        }
    }
}
