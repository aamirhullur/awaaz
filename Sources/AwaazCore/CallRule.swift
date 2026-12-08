// ADR 0017 D35
/// What Awaaz does when a call starts in an app: ask, record without asking, or stay silent.
public enum CallRule: String, Codable, Sendable, Hashable, CaseIterable {
    case ask
    case always
    case never
}
