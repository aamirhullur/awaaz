/// Picks the profile for a bundle identifier: exact match, then the longest `.*` wildcard, then the default.
public struct AppProfileResolver: Sendable, Equatable {
    private let profiles: [AppProfile]
    private let fallback: AppProfile

    public init(profiles: [AppProfile], default fallback: AppProfile = .default) {
        self.profiles = profiles
        self.fallback = fallback
    }

    /// The profile for `bundleID`, or the default when it is nil, empty or unknown.
    public func profile(for bundleID: String?) -> AppProfile {
        guard let bundleID, !bundleID.isEmpty else { return fallback }
        let wanted = bundleID.lowercased()
        let matches = profiles.compactMap { profile in
            profile.bundleIDs.compactMap { Self.strength(of: $0.lowercased(), for: wanted) }.max()
                .map { (profile, strength: $0) }
        }
        return matches.max { $0.strength < $1.strength }?.0 ?? fallback
    }

    private static func strength(of pattern: String, for bundleID: String) -> Int? {
        if pattern == bundleID { return .max }
        guard pattern.hasSuffix("*") else { return nil }
        let prefix = pattern.dropLast()
        return bundleID.hasPrefix(prefix) ? prefix.count : nil
    }
}
