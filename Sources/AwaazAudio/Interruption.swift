// ADR 0003 D234
enum Interruption: Sendable {
    case loss
    case rateChange

    var patience: Duration {
        switch self {
        case .loss: .seconds(3)
        case .rateChange: .seconds(10)
        }
    }

    // ADR 0003 D235
    func unheard(in gap: Duration) -> Duration {
        switch self {
        case .loss: gap
        case .rateChange: gap < .seconds(2) ? .zero : gap
        }
    }
}
