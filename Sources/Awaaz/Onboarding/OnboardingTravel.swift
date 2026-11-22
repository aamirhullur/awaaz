import CoreGraphics

enum OnboardingTravel: Equatable {
    case forward
    case back
    case landed

    // ADR 0011 D192
    func slide(reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        return switch self {
        case .forward: 1
        case .back: -1
        case .landed: 0
        }
    }
}
