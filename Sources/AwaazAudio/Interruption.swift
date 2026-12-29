// ADR 0003 D234
/// Why a running take's audio broke off, and so how long it may stay away.
enum Interruption: Sendable {
    /// An input of the take went away, and the take needs another one.
    case loss
    /// The input is still there and is opened again at its new rate.
    case rateChange

    /// How long the opening, and after it the first audio, may take before the take goes on without that input.
    var patience: Duration {
        switch self {
        case .loss: .seconds(3)
        case .rateChange: .seconds(10)
        }
    }

    // ADR 0003 D235
    /// What of a gap without audio counts as words that went unheard.
    func unheard(in gap: Duration) -> Duration {
        switch self {
        case .loss: gap
        case .rateChange: gap < .seconds(2) ? .zero : gap
        }
    }
}
