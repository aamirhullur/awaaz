import SwiftUI

// ADR 0011 D358
nonisolated struct DispatchFrame: Equatable {
    var progress: Double = 0
    var opacity: Double = 1
    var contentOpacity: Double = 1

    static let still = DispatchFrame()

    static let duration = Brand.Timing.dispatchLead + Brand.Timing.dispatch

    static func at(_ elapsed: Double) -> DispatchFrame {
        let shape = max(0, elapsed - Brand.Timing.dispatchLead.seconds)
        let content = Brand.Motion.contentOut.value(target: 1.0, time: max(0, elapsed))
        return DispatchFrame(
            progress: min(1, max(0, Brand.Motion.dispatch.value(target: 1.0, time: shape))),
            opacity: max(0, 1 - shape / Brand.Timing.dispatch.seconds),
            contentOpacity: min(1, max(0, 1 - content)))
    }
}
