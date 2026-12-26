import SwiftUI

// ADR 0011 D402
struct SpeakerSuggestion {
    let suggested: SuggestedName
    let accept: () -> Void
    // ADR 0011 D421
    var show: (() -> Void)?

    var name: String { suggested.name }
    var why: String { suggested.why }
}

extension SpeakerSuggestion {
    init?(
        for voice: MeetingConversation.Voice, in suggestions: [UUID: SuggestedName],
        canRename: Bool, accept: @escaping (UUID) -> Void, show: ((Int64) -> Void)? = nil
    ) {
        guard canRename, case .speaker(let id) = voice, let suggested = suggestions[id] else {
            return nil
        }
        self.init(suggested: suggested, accept: { accept(id) })
        if let show, let line = suggested.line { self.show = { show(line) } }
    }

    func closing(_ close: @escaping () -> Void) -> SpeakerSuggestion {
        SpeakerSuggestion(
            suggested: suggested,
            accept: {
                close()
                accept()
            },
            show: show.map { show in
                return {
                    close()
                    show()
                }
            })
    }
}

// ADR 0011 D402
struct SpeakerSuggestionButton: View {
    let suggestion: SpeakerSuggestion
    let speaker: String
    var trailing = ""
    @State private var isHovered = false

    var body: some View {
        let _ = BenchCount.hit("SpeakerSuggestionButton")
        let wash = Brand.Meetings.nameWash
        Button(action: suggestion.accept) {
            HStack(spacing: 0) {
                CappedWidth(cap: Brand.Meetings.suggestionWidth) {
                    HStack(spacing: 0) {
                        Text(suggestion.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text("?")
                            .fixedSize()
                    }
                    .foregroundStyle(Brand.Color.accent)
                }
                .background {
                    RoundedRectangle(
                        cornerRadius: Brand.Meetings.nameWashRadius, style: .continuous
                    )
                    .fill(isHovered ? Brand.Color.hover : Color.clear)
                    .padding(.horizontal, -wash)
                }
                if !trailing.isEmpty {
                    Text(trailing)
                }
            }
        }
        .buttonStyle(SpeakerSuggestionStyle())
        .onHover { isHovered = $0 }
        .animation(Brand.Motion.fade, value: isHovered)
        .padding(.leading, 2 * wash + Brand.Spacing.sm)
        .help("\(suggestion.why) Click to name \(speaker) as \(suggestion.name).")
        .accessibilityLabel("Name \(speaker) as \(suggestion.name)")
        .accessibilityHint(suggestion.why)
        .accessibilityIdentifier("meetings.suggestion")
    }
}

// ADR 0011 D402
struct CappedWidth: Layout {
    let cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? cap, cap)
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
            ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct SpeakerSuggestionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let _ = BenchCount.hit("Styled")
            let reach = Brand.Meetings.nameReach
            configuration.label
                .padding(.vertical, reach)
                .contentShape(Rectangle())
                .padding(.vertical, -reach)
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(Brand.Control.press, value: configuration.isPressed)
        }
    }
}
