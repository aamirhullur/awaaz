import AppKit
import SwiftUI

// ADR 0011 D387
struct AskCard: View {
    struct Ask: Equatable {
        let bundleID: String
        let call: String
        let ruleName: String
        // ADR 0017 D54
        var event: String? = nil
        // ADR 0017 D35
        var takesAlways = true

        var title: String { event.map { "Keep \($0) as text?" } ?? "Keep this \(call) as text?" }
        var alwaysTitle: String { "Always for \(ruleName)" }
        var neverHelp: String {
            let never = "Awaaz will not ask about \(ruleName) calls again"
            guard !takesAlways else { return never }
            return
                "\(never). A call Awaaz can name in \(ruleName), such as Google Meet, still asks."
        }
    }

    static let promise = "Words and screens stay on this Mac. No audio."
    static let neverTitle = "Never ask"

    let ask: Ask
    let icon: NSImage?
    let keep: (Bool) -> Void
    let notNow: () -> Void
    let never: () -> Void
    @State private var always: Bool

    init(
        ask: Ask, icon: NSImage? = nil, always: Bool = false,
        keep: @escaping (Bool) -> Void = { _ in },
        notNow: @escaping () -> Void = {},
        never: @escaping () -> Void = {}
    ) {
        self.ask = ask
        self.icon = icon
        self.keep = keep
        self.notNow = notNow
        self.never = never
        _always = State(initialValue: always)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Meeting.cardGap) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    RoundedRectangle(cornerRadius: Brand.Meeting.askIconRadius, style: .continuous)
                        .fill(Brand.Color.selection)
                        .overlay {
                            RoundedRectangle(
                                cornerRadius: Brand.Meeting.askIconRadius, style: .continuous
                            )
                            .strokeBorder(Brand.Color.hairline)
                        }
                        .overlay {
                            Image(systemName: Brand.Symbol.meetingFallbackApp)
                                .font(Brand.Meeting.askFallbackGlyph)
                                .foregroundStyle(Brand.Color.textSecondary)
                        }
                }
            }
            .frame(width: Brand.Meeting.askIconSize, height: Brand.Meeting.askIconSize)
            .accessibilityHidden(true)
            .layoutProbe("icon")
            VStack(alignment: .leading, spacing: Brand.Meeting.cardTextGap) {
                Text(ask.title)
                    .font(Brand.Meeting.title)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("meeting.ask.title")
                    .layoutProbe("title")
                Text(Self.promise)
                    .font(Brand.Meeting.cardDetail)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .layoutProbe("promise")
                HStack(spacing: Brand.Meeting.cardButtonGap) {
                    // ADR 0017 D35
                    if ask.takesAlways {
                        Toggle(ask.alwaysTitle, isOn: $always)
                            .toggleStyle(Check())
                            .font(Brand.Meeting.cardDetail)
                            .foregroundStyle(Brand.Color.textSecondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("meeting.ask.always")
                            .layoutProbe("always")
                    }
                    Spacer(minLength: Brand.Meeting.cardButtonGap)
                    // ADR 0011 D387
                    Button(Self.neverTitle, action: never)
                        .buttonStyle(.plain)
                        .font(Brand.Meeting.cardDetail)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .fixedSize()
                        .help(ask.neverHelp)
                        .accessibilityLabel("Never ask about \(ask.ruleName) calls")
                        .accessibilityIdentifier("meeting.ask.never")
                        .layoutProbe("never")
                    Button("Not now", action: notNow)
                        .buttonStyle(AwaazButtonStyle(kind: .secondary, size: .small))
                        .fixedSize()
                        .layoutProbe("notNow")
                    Button("Keep") { keep(always && ask.takesAlways) }
                        .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                        .fixedSize()
                        .accessibilityHint("Keeps this call as text")
                        .layoutProbe("keep")
                }
                .padding(.top, Brand.Meeting.askRowGap)
            }
            .lineLimit(1)
        }
        .padding(.horizontal, Brand.Meeting.padding)
        .padding(.top, Brand.Meeting.padding)
        .padding(.bottom, Brand.Meeting.cardPaddingBottom)
        .frame(width: Brand.Meeting.askWidth)
        // ADR 0013 D285
        .layoutProbe("card")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting.ask")
    }

    // ADR 0011 D387
    private struct Check: ToggleStyle {
        func makeBody(configuration: Configuration) -> some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: Brand.Meeting.askCheckGap) {
                    RoundedRectangle(cornerRadius: Brand.Meeting.askCheckRadius, style: .continuous)
                        .fill(configuration.isOn ? Color.accentColor : Brand.Color.control)
                        .overlay {
                            RoundedRectangle(
                                cornerRadius: Brand.Meeting.askCheckRadius, style: .continuous
                            )
                            .strokeBorder(
                                configuration.isOn ? .clear : Brand.Color.floatingEdge,
                                lineWidth: Brand.Meeting.askCheckEdge)
                        }
                        .overlay {
                            if configuration.isOn {
                                Image(systemName: "checkmark")
                                    .font(Brand.Meeting.askCheckMark)
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(
                            width: Brand.Meeting.askCheckSize, height: Brand.Meeting.askCheckSize)
                    configuration.label
                        .layoutProbe("always.label")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(configuration.isOn ? "on" : "off"))
            .accessibilityAddTraits(.isToggle)
        }
    }
}
