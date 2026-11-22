import SwiftUI

extension Brand.Motion {
    // ADR 0011 D93
    public nonisolated struct RowSwap: Sendable {
        public enum Curve: Sendable {
            case spring(Spring)
            case eased(UnitCurve, duration: Double)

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

        public let removal: Curve
        public let insertion: Curve
        // ADR 0011 D94
        public let insertionDelay: Double
        // ADR 0011 D95
        public let rise: CGFloat
        // ADR 0011 D96
        public let blur: CGFloat

        public func outgoingOpacity(elapsed: Double) -> Double {
            1 - removal.progress(elapsed: elapsed)
        }

        public func incomingOpacity(elapsed: Double) -> Double {
            insertion.progress(elapsed: elapsed - insertionDelay)
        }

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

private nonisolated struct RowSwapEffect: ViewModifier {
    let opacity: Double
    let rise: CGFloat
    let blur: CGFloat

    func body(content: Content) -> some View {
        content.opacity(opacity).offset(y: rise).blur(radius: blur)
    }
}
