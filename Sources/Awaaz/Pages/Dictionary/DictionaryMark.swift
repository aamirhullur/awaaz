import SwiftUI

struct DictionaryMark: View {
    enum Side {
        case heard
        case written
    }

    let text: String
    let side: Side

    var body: some View {
        let _ = BenchCount.hit("DictionaryMark")
        Text(text)
            .strikethrough(side == .heard, color: color)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, Brand.Window.pairTintInset)
            .background(
                color.opacity(Brand.Window.pairTintOpacity),
                in: RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous))
    }

    private var color: Color {
        switch side {
        case .heard: Brand.Color.listening
        case .written: Brand.Color.writing
        }
    }
}

struct DictionaryArrow: View {
    var body: some View {
        let _ = BenchCount.hit("DictionaryArrow")
        Image(systemName: Brand.Symbol.pairArrow)
            .font(.system(size: Brand.Window.pairArrowSize, weight: .medium))
            .foregroundStyle(Brand.Color.textTertiary)
            .accessibilityHidden(true)
    }
}

struct DictionaryPair: View {
    let heard: String
    let written: String

    var body: some View {
        let _ = BenchCount.hit("DictionaryPair")
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            DictionaryMark(text: heard, side: .heard)
            DictionaryArrow()
            DictionaryMark(text: written, side: .written)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(heard), written as \(written)")
    }
}
