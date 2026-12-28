extension String {
    /// How many UTF-8 bytes this text and `other` have in common from the start.
    public func sharedStart(with other: String) -> Int {
        var shared = 0
        for (one, two) in zip(utf8, other.utf8) {
            guard one == two else { break }
            shared += 1
        }
        return shared
    }
}
