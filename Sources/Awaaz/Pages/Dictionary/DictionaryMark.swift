import SwiftUI

/// A heard or written word as the Dictionary draws it: the heard side struck through in the
/// voice's amber, the written side in the writing's slate blue, each on a faint tint of its color.
struct DictionaryMark: View {
    enum Side {
        case heard
        case written
    }

    let text: String
    let side: Side

    var body: some View {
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

/// The arrow from a heard word to what is written for it.
struct DictionaryArrow: View {
    var body: some View {
        Image(systemName: Brand.Symbol.pairArrow)
            .font(.system(size: Brand.Window.pairArrowSize, weight: .medium))
            .foregroundStyle(Brand.Color.textTertiary)
            .accessibilityHidden(true)
    }
}

/// A heard word, the arrow, and what is written for it, as the learning summary shows them.
struct DictionaryPair: View {
    let heard: String
    let written: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            DictionaryMark(text: heard, side: .heard)
            DictionaryArrow()
            DictionaryMark(text: written, side: .written)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(heard), written as \(written)")
    }
}
