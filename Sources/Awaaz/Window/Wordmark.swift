import SwiftUI

// ADR 0011 D326
struct Wordmark: View {
    @Environment(\.appFlavor) private var flavor

    var body: some View {
        HStack(spacing: Brand.Sidebar.markGap) {
            Mark()
                .frame(width: Brand.Sidebar.markSize, height: Brand.Sidebar.markSize)
            Text(verbatim: "awaaz")
                .font(Brand.Sidebar.wordmark)
                .tracking(Brand.Sidebar.wordmarkTracking)
                .foregroundStyle(Brand.Color.textPrimary)
            if let tag = flavor.tag {
                FlavorTag(tag: tag)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flavor.tag == nil ? "awaaz" : "awaaz dev")
    }
}

// ADR 0011 D53
struct FlavorTag: View {
    let tag: String

    var body: some View {
        Text(verbatim: tag)
            .font(Brand.Sidebar.tag)
            .tracking(Brand.Sidebar.tagTracking)
            .foregroundStyle(Brand.Color.writing)
            .padding(Brand.Sidebar.tagPadding)
            .background(Brand.Color.writing.opacity(Brand.Sidebar.tagFillOpacity), in: Capsule())
    }
}

// ADR 0011 D326
struct Mark: View {
    var body: some View {
        ZStack {
            MarkWave()
                .stroke(Brand.Color.listening, style: Self.stroke)
            MarkCaret()
                .stroke(Brand.Color.textPrimary, style: Self.stroke)
        }
    }

    private static let stroke = StrokeStyle(
        lineWidth: Brand.Sidebar.markSize * MarkWave.strokeFraction, lineCap: .round,
        lineJoin: .round)
}

// ADR 0011 D327
private nonisolated struct MarkWave: Shape {
    static let strokeFraction: CGFloat = 0.138

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        }
        var path = Path()
        path.move(to: point(2, 50))
        // ADR 0011 D328
        path.addCurve(to: point(19.5, 34), control1: point(7.83, 41.62), control2: point(13.67, 34))
        path.addCurve(to: point(37, 50), control1: point(25.33, 34), control2: point(31.17, 41.62))
        path.addCurve(
            to: point(54.5, 66), control1: point(42.83, 58.38), control2: point(48.67, 66))
        path.addCurve(to: point(72, 50), control1: point(60.33, 66), control2: point(66.17, 58.38))
        return path
    }
}

// ADR 0011 D329
private nonisolated struct MarkCaret: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 93 * unit, y: rect.minY + 24.4 * unit))
        path.addLine(to: CGPoint(x: rect.minX + 93 * unit, y: rect.minY + 75.6 * unit))
        return path
    }
}
