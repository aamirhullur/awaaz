import AwaazCore
import AwaazParakeet
import AwaazRemote
import AwaazSpeech
import AwaazStore
import Foundation

nonisolated struct AppHearing: RemoteHearing {
    // ADR 0010 D107
    weak var app: AppState?

    // ADR 0001 D75
    @MainActor func status() async -> RemoteStatus {
        RemoteStatus(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String ?? "unknown",
            english: app.map { Self.english(in: $0) } ?? .missing,
            takeRunning: app.map { !$0.coordinator.line.acceptsRemoteRequest } ?? false)
    }

    // ADR 0015 D14
    @MainActor func allows(_ ask: Ask) async -> Bool {
        guard let app else { return false }
        let allowed = app.settings.otherAppsMay.contains(ask.access)
        app.recentRequests.note(ask, refused: !allowed)
        return allowed
    }

    @concurrent func meetings(
        _ request: MeetingsRequest
    ) async throws(TranscribeFailure) -> Reply {
        guard let app, let store = await app.coordinator.store else { throw .internal }
        return try MeetingReply.reply(to: request, from: store)
    }

    // ADR 0010 D106
    @MainActor func meet(_ signal: MeetSignal, call: Int) {
        guard let app, app.settings.otherAppsMay.contains(.meetNames) else { return }
        app.meetings.meet.receive(signal, call: call)
    }

    @MainActor private static func english(in app: AppState) -> ModelState {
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

    @MainActor func transcribe(
        _ request: TranscribeRequest, audio: Int32,
        updates: @escaping @Sendable (AwaazRemote.TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript {
        guard let app else { throw .internal }
        let locale =
            request.locale.map(Locale.init(identifier:)) ?? app.settings.locale ?? .current
        let engine: AwaazRemote.Engine =
            RoutedRecognizer.hearsWithApple(locale, unified: app.unified != nil)
            ? .apple : .parakeet
        let heard = try await app.coordinator.hear(
            audio: audio, locale: locale, shaped: request.shaped
        ) { updates(AwaazRemote.TranscriptUpdate(text: $0.text)) }
        .get()
        return Transcript(text: heard.text, heard: heard.duration, engine: engine)
    }
}
