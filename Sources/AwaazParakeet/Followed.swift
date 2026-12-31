/// A value, and a stream of it for each reader who follows its changes.
struct Followed<Value: Equatable & Sendable> {
    private(set) var value: Value
    private var followers: [AsyncStream<Value>.Continuation] = []

    init(_ value: Value) {
        self.value = value
    }

    mutating func set(_ new: Value) {
        guard new != value else { return }
        value = new
        followers.removeAll { follower in
            if case .terminated = follower.yield(new) { true } else { false }
        }
    }

    /// The value now and at every change.
    mutating func updates() -> AsyncStream<Value> {
        let (stream, follower) = AsyncStream<Value>.makeStream()
        follower.yield(value)
        followers.append(follower)
        return stream
    }
}
