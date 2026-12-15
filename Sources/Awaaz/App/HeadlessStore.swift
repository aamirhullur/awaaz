import AwaazStore

// ADR 0012 D74
final class HeadlessStore {
    private let opener: @MainActor () async throws -> StoreOpener.Opened
    private var opening: Task<StoreOpener.Opened, any Error>?

    init(
        opener: @escaping @MainActor () async throws -> StoreOpener.Opened = {
            try await StoreOpener.open(sweepsScratch: false)
        }
    ) {
        self.opener = opener
    }

    func open() async throws -> StoreOpener.Opened {
        if let opening { return try await opening.value }
        let started = Task { [opener] in try await opener() }
        opening = started
        return try await started.value
    }

    var opened: TakeStore? {
        get async { try? await opening?.value.store }
    }
}
