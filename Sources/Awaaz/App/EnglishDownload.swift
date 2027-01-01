import AwaazParakeet
import Foundation
import Observation
import os

// ADR 0002 D7
@Observable
final class EnglishDownload {
    enum Phase: Equatable {
        case notNeeded
        case waiting
        // ADR 0010 D29
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    private(set) var phase: Phase
    let byteCount = ModelArchive.english.byteCount
    @ObservationIgnored var installed: (URL) -> Void = { _ in }
    @ObservationIgnored private let downloader: ModelDownloader?
    // ADR 0002 D8
    @ObservationIgnored private var unpacked: URL?
    @ObservationIgnored private var watching = false

    init(location: ModelLocation, downloads: Bool, downloader: @autoclosure () -> ModelDownloader) {
        switch (location, downloads) {
        case (.missing, true):
            phase = .waiting
            self.downloader = downloader()
        case (.downloaded, true):
            phase = .ready
            self.downloader = nil
        case (.bundled, _), (_, false):
            phase = .notNeeded
            self.downloader = nil
        }
    }

    init(showing phase: Phase) {
        self.phase = phase
        downloader = nil
    }

    var downloads: Bool { phase != .notNeeded }

    func start() {
        switch phase {
        case .waiting, .failed: break
        case .notNeeded, .downloading, .preparing, .ready: return
        }
        if let unpacked { return install(unpacked) }
        guard let downloader else { return }
        watch(downloader)
        Task { await downloader.start() }
    }

    private func install(_ directory: URL) {
        phase = .preparing
        installed(directory)
    }

    func loaded() {
        phase = .ready
    }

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
            install(directory)
        case .failed(let failure):
            phase = .failed(Self.message(for: failure))
        }
    }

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
