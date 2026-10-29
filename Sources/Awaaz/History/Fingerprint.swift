import SwiftUI

/// A take's level trace at 34 by 12 pt, the same drawing as the preview's trace: listening amber,
/// or textTertiary at 60 percent for takes under five seconds.
struct Fingerprint: View {
    let levels: [UInt8]
    let isQuiet: Bool

    var body: some View {
        let levels = levels
        let color = isQuiet ? Brand.Color.textTertiary : Brand.Color.listening
        Canvas { context, size in
            context.stroke(
                TracePath.fingerprint(levels, in: size),
                with: .color(color),
                style: StrokeStyle(
                    lineWidth: Brand.Panel.traceStroke, lineCap: .round, lineJoin: .round))
        }
        .frame(
            width: Brand.Window.fingerprintSize.width, height: Brand.Window.fingerprintSize.height
        )
        .opacity(isQuiet ? Brand.Window.quietFingerprintOpacity : 1)
        .accessibilityHidden(true)
    }
}
