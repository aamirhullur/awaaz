import SwiftUI

/// The mark and the name at the top of the sidebar: the wave in the voice's amber ending at a
/// caret in the text color, then `awaaz`, tight, as the brand sets the wordmark. Awaaz Dev puts a
/// quiet DEV tag after it, in the slate blue of its icon, so its window never passes for Awaaz's.
struct Wordmark: View {
    @Environment(\.appFlavor) private var flavor

    var body: some View {
        HStack(spacing: Brand.Sidebar.markGap) {
            ZStack {
                MarkWave()
                    .stroke(Brand.Color.listening, style: Self.stroke)
                MarkCaret()
                    .stroke(Brand.Color.textPrimary, style: Self.stroke)
            }
            .frame(width: Brand.Sidebar.markSize, height: Brand.Sidebar.markSize)
            Text(verbatim: "awaaz")
                .font(Brand.Sidebar.wordmark)
                .tracking(Brand.Sidebar.wordmarkTracking)
                .foregroundStyle(Brand.Color.textPrimary)
            if let tag = flavor.tag {
                Text(verbatim: tag)
                    .font(Brand.Sidebar.tag)
                    .tracking(Brand.Sidebar.tagTracking)
                    .foregroundStyle(Brand.Color.writing)
                    .padding(Brand.Sidebar.tagPadding)
                    .background(
                        Brand.Color.writing.opacity(Brand.Sidebar.tagFillOpacity), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flavor.tag == nil ? "awaaz" : "awaaz dev")
    }

    /// The mark's stroke, 0.138 of its width with round caps.
    private static let stroke = StrokeStyle(
        lineWidth: Brand.Sidebar.markSize * MarkWave.strokeFraction, lineCap: .round,
        lineJoin: .round)
}

/// The mark's wave: one full period over 0.70 of the width, amplitude 0.16, on the middle line;
/// the icon's geometry on a 100 unit square.
private nonisolated struct MarkWave: Shape {
    static let strokeFraction: CGFloat = 0.138

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        }
        var path = Path()
        path.move(to: point(2, 50))
        // Quarter-period cubics: steepest at the middle line, flat only at the crests, as a sine.
        path.addCurve(to: point(19.5, 34), control1: point(7.83, 41.62), control2: point(13.67, 34))
        path.addCurve(to: point(37, 50), control1: point(25.33, 34), control2: point(31.17, 41.62))
        path.addCurve(
            to: point(54.5, 66), control1: point(42.83, 58.38), control2: point(48.67, 66))
        path.addCurve(to: point(72, 50), control1: point(60.33, 66), control2: point(66.17, 58.38))
        return path
    }
}

/// The mark's caret: 0.65 of the width tall, after a gap of 0.16.
private nonisolated struct MarkCaret: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 93 * unit, y: rect.minY + 24.4 * unit))
        path.addLine(to: CGPoint(x: rect.minX + 93 * unit, y: rect.minY + 75.6 * unit))
        return path
    }
}
