import SwiftUI

/// An open take's player track: its level trace across the row in the voice's amber, the
/// drawing its fingerprint is, with a playhead while the take is loaded. A click or a drag
/// moves the playhead.
struct TakeWaveform: View {
    let levels: [UInt8]
    /// How far playback is, 0 to 1; nil while the take is not loaded.
    let progress: Double?
    let seek: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            let levels = levels
            let progress = progress
            Canvas { context, size in
                context.stroke(
                    TracePath.fingerprint(levels, in: size),
                    with: .color(Brand.Color.listening),
                    style: StrokeStyle(
                        lineWidth: Brand.Panel.traceStroke, lineCap: .round, lineJoin: .round))
                if let progress {
                    let width = Brand.Journal.playheadWidth
                    let x = min(max(progress, 0), 1) * (size.width - width)
                    context.fill(
                        Path(
                            roundedRect: CGRect(x: x, y: 0, width: width, height: size.height),
                            cornerRadius: width / 2),
                        with: .color(Brand.Color.textPrimary))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    guard progress != nil, proxy.size.width > 0 else { return }
                    seek(min(max(value.location.x / proxy.size.width, 0), 1))
                })
        }
        .frame(height: Brand.Journal.waveformHeight)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int(((progress ?? 0) * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            guard let progress else { return }
            seek(min(max(progress + (direction == .increment ? 0.1 : -0.1), 0), 1))
        }
    }
}
