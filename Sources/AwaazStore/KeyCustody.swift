/// Where the DataKey lives between launches; each implementation is one storage backend.
public protocol KeyCustody: Sendable {
    /// Returns the stored DataKey, creating and storing a fresh one on first use.
    func loadOrCreate() throws -> DataKey
}
