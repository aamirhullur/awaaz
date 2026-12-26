import SwiftUI

struct HistoryQuietRow: View {
    let gap: HistoryQuietGap

    var body: some View {
        let _ = BenchCount.hit("HistoryQuietRow")
        HStack(spacing: Brand.Spacing.md) {
            Text(gap.label)
                .font(Brand.Journal.quiet)
                .foregroundStyle(Brand.Color.textTertiary)
                .fixedSize()
            Line()
                .stroke(
                    Brand.Color.hairline,
                    style: StrokeStyle(
                        lineWidth: Brand.Panel.edgeWidth, dash: Brand.Journal.quietDash)
                )
                .frame(height: Brand.Panel.edgeWidth)
        }
        .padding(
            .leading,
            Brand.Journal.rowPadding + Brand.Journal.timeColumnWidth + Brand.Journal.columnGap
        )
        .padding(.trailing, Brand.Journal.rowPadding)
        .frame(height: Brand.Journal.quietHeight)
        .accessibilityElement(children: .combine)
    }

    nonisolated private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}
