import SwiftUI

// ADR 0011 D398
struct SpeakerSuggestion {
    let name: String
    let accept: () -> Void
}

// ADR 0011 D398
struct SpeakerSuggestionButton: View {
    let suggestion: SpeakerSuggestion
    let speaker: String

    var body: some View {
        Button(action: suggestion.accept) {
            Text(suggestion.name + "?")
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: Brand.Meetings.suggestionWidth, alignment: .leading)
        }
        .buttonStyle(SpeakerSuggestionStyle())
        .padding(.leading, Brand.Spacing.xs)
        .help("Sounds like \(suggestion.name). Click to name \(speaker) \(suggestion.name).")
        .accessibilityLabel("Name \(speaker) \(suggestion.name)")
        .accessibilityHint("This voice sounds like \(suggestion.name).")
        .accessibilityIdentifier("meetings.suggestion")
    }
}

struct SpeakerSuggestionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(Brand.Color.accent)
                .padding(.horizontal, Brand.Meetings.nameWash)
                .background {
                    RoundedRectangle(
                        cornerRadius: Brand.Meetings.nameWashRadius, style: .continuous
                    )
                    .fill(
                        isHovered || configuration.isPressed
                            ? Brand.Color.picked : Brand.Color.hover)
                }
                .contentShape(Rectangle())
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .onHover { isHovered = $0 }
                .animation(Brand.Motion.fade, value: isHovered)
                .animation(Brand.Control.press, value: configuration.isPressed)
        }
    }
}
