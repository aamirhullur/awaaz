import Testing

/// Every test that drives the app, one at a time: they share the screen, the pasteboard and
/// the E2E bundle id. Each nested suite is a screen or a feature; each test launches its own
/// app on its own throwaway folder and ends it.
@Suite(.serialized, .e2e) @MainActor struct E2E {
    init() async {
        await AppSession.endStrays()
    }
}
