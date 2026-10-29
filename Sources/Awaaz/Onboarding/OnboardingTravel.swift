import CoreGraphics

/// Which way the last step change went, for the step's transition: Set up, Continue and Skip go
/// forward, Back goes back, and the first take landing changes the step in place.
enum OnboardingTravel: Equatable {
    case forward
    case back
    case landed

    /// The side the incoming step slides in from, which the outgoing one leaves away from: 1 for
    /// the trailing side, -1 for the leading side, 0 for a crossfade in place. The landing never
    /// slides, and neither does anything under Reduce motion.
    func slide(reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        return switch self {
        case .forward: 1
        case .back: -1
        case .landed: 0
        }
    }
}
