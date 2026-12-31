extension Clock where Duration == Swift.Duration {
    func after(
        _ delay: Swift.Duration, _ work: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never> {
        Task {
            try? await self.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await work()
        }
    }
}
