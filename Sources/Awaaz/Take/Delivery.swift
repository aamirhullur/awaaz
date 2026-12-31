import AwaazCore

enum Delivery: Equatable {
    case pasted
    case landed(Landing)
    case carried
    case clipboard
    // ADR 0005 D20
    case refused
    case rejected
    // ADR 0001 D5
    case held

    var landing: Landing? {
        if case .landed(let landing) = self { landing } else { nil }
    }
}
