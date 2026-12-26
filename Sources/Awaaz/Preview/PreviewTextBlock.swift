import AppKit
import SwiftUI

// ADR 0011 D281
struct PreviewTextBlock: View {
    let text: PreviewText
    let isRunning: Bool
    let height: CGFloat
    let onNaturalHeight: (CGFloat) -> Void
    @Environment(\.self) private var environment
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var settledText: PreviewText?

    var body: some View {
        let _ = BenchCount.hit("PreviewTextBlock")
        let settled = BenchSwitch.shared.still && settledText == text
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning || settled)) { timeline in
            let now = settled ? Date.distantFuture : timeline.date
            let words = text.visible(at: now)
            Self.composed(words)
                .font(Brand.Font.previewText)
                .lineSpacing(Self.lineSpacing)
                .foregroundStyle(Color.white)
                .textRenderer(renderer(words: words, now: now))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { natural in
                    onNaturalHeight(natural)
                }
        }
        .task(id: text) {
            let shown = text
            let arrive = reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive
            let ends = shown.words.reduce(
                shown.settlesAt(
                    firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
                    in: reduceMotion
                        ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn)
            ) { max($0, ($1.arriveStart ?? .distantPast).addingTimeInterval(arrive.duration)) }
            let left = ends.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            if !Task.isCancelled { settledText = shown }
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
