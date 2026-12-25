import AppKit
import SwiftUI

// ADR 0011 D281
struct OldTextBlock: View {
    let text: PreviewText
    let isRunning: Bool
    let height: CGFloat
    let onNaturalHeight: (CGFloat) -> Void
    @Environment(\.self) private var environment
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { timeline in
            let _ = PreviewView.ticks += 1
            let words = (text.isLeaving(at: timeline.date) ? text.leaving : text.words)
            Self.composed(words)
                .font(Brand.Font.previewText)
                .lineSpacing(Self.lineSpacing)
                .foregroundStyle(Color.white)
                .textRenderer(renderer(words: words, now: timeline.date))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { natural in
                    onNaturalHeight(natural)
                }
        }
        .frame(height: min(height, Self.maxHeight), alignment: .bottom)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.words.map(\.text).joined())
    }

    private func renderer(words: [PreviewText.Word], now: Date) -> OldWordRenderer {
        let volatile = contrast == .increased ? Brand.Color.textSecondary : Brand.Color.volatileText
        return OldWordRenderer(
            words: words, now: now,
            primary: Brand.Color.textPrimary.resolve(in: environment),
            volatile: volatile.resolve(in: environment),
            firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
            arrive: reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive,
            settleOut: reduceMotion
                ? Brand.Motion.Reduced.textSettleOut : Brand.Motion.textSettleOut,
            settleIn: reduceMotion ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn)
    }

    private static func composed(_ words: [PreviewText.Word]) -> Text {
        words.enumerated().reduce(Text(verbatim: "")) { text, item in
            let word = Text(verbatim: item.element.text)
                .customAttribute(PreviewWordIndex(index: item.offset))
            return Text("\(text)\(word)")
        }
    }

    // ADR 0011 D282
    private static let lineSpacing: CGFloat = {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.previewText)
        let natural = font.ascender - font.descender + font.leading
        return max(0, Brand.Font.Leading.previewText - natural)
    }()

    static let maxHeight = CGFloat(Brand.Panel.maxVisibleLines) * Brand.Font.Leading.previewText
}
