/// Holds a DataKey for the life of the process; for tests and previews.
public struct InMemoryKeyCustody: KeyCustody {
    private let key: DataKey

    /// Custody over the given key, or a fresh random one.
    public init(key: DataKey = .random()) {
        self.key = key
    }

    public func loadOrCreate() throws -> DataKey {
        key
    }
}
