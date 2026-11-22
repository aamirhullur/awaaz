import Testing

// ADR 0013 D114
@Suite(.serialized, .e2e) @MainActor struct E2E {
    init() async {
        await AppSession.endStrays()
    }
}
