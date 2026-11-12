import SwiftUI

extension Brand.Motion {
    /// How one element of the caption row (indicator, caption, trailing hint or Done) replaces
    /// another: the old one fades out fast, then the new one arrives, so two captions are never
    /// legible at once. A symmetric crossfade drew "Copied." over "Writing" for about 100 ms in a
    /// 60 fps recording (2026-11-12).
    public nonisolated struct RowSwap: Sendable {
        /// One side's opacity over time.
        public enum Curve: Sendable {
            case spring(Spring)
            case eased(UnitCurve, duration: Double)

            /// Progress in 0...1, `elapsed` seconds after this side starts.
            public func progress(elapsed: Double) -> Double {
                guard elapsed > 0 else { return 0 }
                switch self {
                case .spring(let spring):
                    return spring.value(target: 1.0, time: elapsed)
                case .eased(let curve, let duration):
                    return elapsed < duration ? curve.value(at: elapsed / duration) : 1
                }
            }

            var animation: Animation {
                switch self {
                case .spring(let spring): .spring(spring)
                case .eased(let curve, let duration): .timingCurve(curve, duration: duration)
                }
            }
        }

        /// The outgoing element fading to 0, starting at once.
        public let removal: Curve
        /// The incoming element fading in, rising and unblurring.
        public let insertion: Curve
        /// Seconds the insertion waits after the removal starts.
        public let insertionDelay: Double
        /// Points the incoming element rises; the outgoing one stays put so it never travels
        /// into the incoming text.
        public let rise: CGFloat
        /// Blur radius at each side's hidden end, so the last and first frames of a word read as
        /// a smudge, not a second legible word.
        public let blur: CGFloat

        /// The outgoing element's opacity `elapsed` seconds into the swap.
        public func outgoingOpacity(elapsed: Double) -> Double {
            1 - removal.progress(elapsed: elapsed)
        }

        /// The incoming element's opacity `elapsed` seconds into the swap.
        public func incomingOpacity(elapsed: Double) -> Double {
            insertion.progress(elapsed: elapsed - insertionDelay)
        }

        /// The transition, each side carrying its own timing.
        public var transition: AnyTransition {
            .asymmetric(
                insertion: .modifier(
                    active: RowSwapEffect(opacity: 0, rise: rise, blur: blur),
                    identity: RowSwapEffect(opacity: 1, rise: 0, blur: 0)
                ).animation(insertion.animation.delay(insertionDelay)),
                removal: .modifier(
                    active: RowSwapEffect(opacity: 0, rise: 0, blur: blur),
                    identity: RowSwapEffect(opacity: 1, rise: 0, blur: 0)
                ).animation(removal.animation))
        }
    }
}

/// One side of a row swap at its hidden or shown end.
private nonisolated struct RowSwapEffect: ViewModifier {
    let opacity: Double
    let rise: CGFloat
    let blur: CGFloat

    func body(content: Content) -> some View {
        content.opacity(opacity).offset(y: rise).blur(radius: blur)
    }
}
