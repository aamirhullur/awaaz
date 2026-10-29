import AppKit
import SwiftUI

/// The live words, one text laid out once at the card's width with plain wrapping, drawn word by
/// word by `PreviewWordRenderer` from the display clock. Past five lines the block keeps its
/// bottom in view and the oldest lines scroll out of the top.
struct PreviewTextBlock: View {
    let text: PreviewText
    let isRunning: Bool
    /// The block's shown height; it follows the natural height with panelGrow.
    let height: CGFloat
    /// Reports the text's natural height whenever it changes.
    let onNaturalHeight: (CGFloat) -> Void
    @Environment(\.self) private var environment
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { timeline in
            let words = text.visible(at: timeline.date)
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

    private func renderer(words: [PreviewText.Word], now: Date) -> PreviewWordRenderer {
        let volatile = contrast == .increased ? Brand.Color.textSecondary : Brand.Color.volatileText
        return PreviewWordRenderer(
            words: words, now: now,
            primary: Brand.Color.textPrimary.resolve(in: environment),
            volatile: volatile.resolve(in: environment),
            firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
            arrive: reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive,
            settleOut: reduceMotion
                ? Brand.Motion.Reduced.textSettleOut : Brand.Motion.textSettleOut,
            settleIn: reduceMotion ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn)
    }

    /// One text, each word's run tagged with its index for the renderer.
    private static func composed(_ words: [PreviewText.Word]) -> Text {
        words.enumerated().reduce(Text(verbatim: "")) { text, item in
            let word = Text(verbatim: item.element.text)
                .customAttribute(PreviewWordIndex(index: item.offset))
            return Text("\(text)\(word)")
        }
    }

    /// The extra spacing that lifts the system line height to the 20 pt leading.
    private static let lineSpacing: CGFloat = {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.previewText)
        let natural = font.ascender - font.descender + font.leading
        return max(0, Brand.Font.Leading.previewText - natural)
    }()

    /// Five lines of 20 pt.
    static let maxHeight = CGFloat(Brand.Panel.maxVisibleLines) * Brand.Font.Leading.previewText
}
