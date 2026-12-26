import SwiftUI

struct Fingerprint: View {
    let levels: [UInt8]
    let isQuiet: Bool

    var body: some View {
        let _ = BenchCount.hit("Fingerprint")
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
