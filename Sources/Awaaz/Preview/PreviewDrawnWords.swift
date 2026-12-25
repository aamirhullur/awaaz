import AppKit
import SwiftUI

// ADR 0011 D428
struct PreviewDrawnWords: View, Equatable {
    let tail: PreviewTail
    let now: Date
    @Environment(\.self) private var environment
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: PreviewDrawnWords, rhs: PreviewDrawnWords) -> Bool {
        lhs.tail == rhs.tail && lhs.now == rhs.now
    }

    var body: some View {
        tail.text
            .font(Brand.Font.previewText)
            .lineSpacing(Self.lineSpacing)
            .foregroundStyle(Color.white)
            .textRenderer(renderer)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var renderer: PreviewWordRenderer {
        let volatile = contrast == .increased ? Brand.Color.textSecondary : Brand.Color.volatileText
        return PreviewWordRenderer(
            words: tail.words, now: now,
            primary: Brand.Color.textPrimary.resolve(in: environment),
            volatile: volatile.resolve(in: environment),
            firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
            arrive: reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive,
            settleOut: reduceMotion
                ? Brand.Motion.Reduced.textSettleOut : Brand.Motion.textSettleOut,
            settleIn: reduceMotion ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn,
            dropped: tail.dropped, lineSpacing: Self.lineSpacing,
            displayScale: environment.displayScale)
    }

    // ADR 0011 D282
    static let lineSpacing: CGFloat = {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.previewText)
        let natural = font.ascender - font.descender + font.leading
        return max(0, Brand.Font.Leading.previewText - natural)
    }()
}
