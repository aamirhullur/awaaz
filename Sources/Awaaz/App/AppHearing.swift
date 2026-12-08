import AwaazCore
import AwaazParakeet
import AwaazRemote
import AwaazSpeech
import AwaazStore
import Foundation

nonisolated struct AppHearing: RemoteHearing {
    let app: AppState

    func status() async -> RemoteStatus {
        await Self.status(of: app)
    }

    func transcribe(
        _ request: TranscribeRequest, audio: Int32,
        updates: @escaping @Sendable (AwaazRemote.TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript {
        try await Self.transcribe(request, audio: audio, in: app, updates: updates).get()
    }

    func allows(_ ask: Ask) async -> Bool {
        await Self.allows(ask, in: app)
    }

    func meetings(_ request: MeetingsRequest) async throws(TranscribeFailure) -> Reply {
        guard let store = await app.coordinator.store else { throw .internal }
        return try await Self.read(request, from: store)
    }

    // ADR 0015 D14
    @MainActor static func allows(_ ask: Ask, in app: AppState) -> Bool {
        let allowed = app.settings.otherAppsMay.contains(ask.access)
        app.recentRequests.note(ask, refused: !allowed)
        return allowed
    }

    func meet(_ signal: MeetSignal, call: Int) async {
        await Self.meet(signal, call: call, in: app)
    }

    // ADR 0010 D106
    @MainActor static func meet(_ signal: MeetSignal, call: Int, in app: AppState) {
        guard app.settings.otherAppsMay.contains(.meetNames) else { return }
        app.meetings.meet.receive(signal, call: call)
    }

    @concurrent static func read(
        _ request: MeetingsRequest, from store: TakeStore
    ) async throws(TranscribeFailure) -> Reply {
        try MeetingReply.reply(to: request, from: store)
    }

    // ADR 0001 D75
    @MainActor static func status(of app: AppState) -> RemoteStatus {
        RemoteStatus(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String ?? "unknown",
            english: english(in: app), takeRunning: !app.coordinator.acceptsRemoteRequest)
    }

    @MainActor static func english(in app: AppState) -> ModelState {
        switch app.englishModel {
        case .ready: return .ready
        case .preparing: return .preparing
        case .failed: return .missing
        case nil: break
        }
        switch app.englishDownload.phase {
        case .waiting, .downloading, .preparing: return .preparing
        case .notNeeded, .ready, .failed: return app.unified == nil ? .missing : .preparing
        }
    }

    @MainActor static func transcribe(
        _ request: TranscribeRequest, audio: Int32, in app: AppState,
        updates: @escaping @Sendable (AwaazRemote.TranscriptUpdate) -> Void
    ) async -> Result<Transcript, TranscribeFailure> {
        let locale =
            request.locale.map(Locale.init(identifier:)) ?? app.settings.locale ?? .current
        let engine: AwaazRemote.Engine =
            RoutedRecognizer.hearsWithApple(locale, unified: app.unified != nil)
            ? .apple : .parakeet
        let heard = await app.coordinator.hear(
            audio: audio, locale: locale, shaped: request.shaped
        ) { update in
            updates(
                AwaazRemote.TranscriptUpdate(text: update.text))
        }
        return heard.map { Transcript(text: $0.text, heard: $0.duration, engine: engine) }
    }
}
