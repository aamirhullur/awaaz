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
        // ADR 0017 D56
        var detail: String {
            takesAlways ? "\(AskCard.promise) Later \(call)s are kept too." : AskCard.promise
        }
        var keepHint: String {
            takesAlways
                ? "Keeps this call as text, and every later \(ruleName) call on its own"
                : "Keeps this call as text"
        }
    }

    static let promise = "Text only, no audio."
    static let notNowTitle = "Not now"

    let ask: Ask
    let icon: NSImage?
    var keep: () -> Void = {}
    var notNow: () -> Void = {}

    var body: some View {
        let _ = BenchCount.hit("AskCard")
        CallCard(id: "meeting.ask", icon: icon, title: ask.title, detail: ask.detail) {
            Button("Keep", action: keep)
                .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                .fixedSize()
                .help(ask.keepHint)
                .accessibilityHint(ask.keepHint)
                .accessibilityIdentifier("meeting.ask.keep")
                .layoutProbe("keep")
            // ADR 0017 D56
            Button(action: notNow) {
                Image(systemName: "xmark")
                    .font(Brand.Meeting.closeGlyph)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .frame(width: Brand.Meeting.closeSize, height: Brand.Meeting.closeSize)
                    .background(Brand.Color.selection, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(Self.notNowTitle)
            .accessibilityLabel(Self.notNowTitle)
            .accessibilityIdentifier("meeting.ask.notNow")
            .layoutProbe("notNow")
        }
    }
}

// ADR 0017 D56
struct KeepingNotice: View {
    let title: String
    let icon: NSImage?
    var stop: () -> Void = {}

    static func title(call: String, event: String?) -> String {
        "Keeping \(event ?? call) as text"
    }

    var body: some View {
        let _ = BenchCount.hit("KeepingNotice")
        CallCard(id: "meeting.keeping", icon: icon, title: title, detail: AskCard.promise) {
            Button("Stop", action: stop)
                .buttonStyle(AwaazButtonStyle(kind: .secondary, size: .small))
                .fixedSize()
                .help("Stops this recording, and asks before the next one")
                .accessibilityHint("Stops this recording, and asks before the next one")
                .accessibilityIdentifier("meeting.keeping.stop")
                .layoutProbe("stop")
        }
    }
}

// ADR 0011 D387
struct CallCard<Controls: View>: View {
    let id: String
    let icon: NSImage?
    let title: String
    let detail: String
    @ViewBuilder let controls: Controls

    var body: some View {
        let _ = BenchCount.hit("CallCard")
        HStack(spacing: Brand.Meeting.cardGap) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    RoundedRectangle(cornerRadius: Brand.Meeting.askIconRadius, style: .continuous)
                        .fill(Brand.Color.selection)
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
                Text(title)
                    .font(Brand.Meeting.title)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .accessibilityIdentifier("\(id).title")
                    .layoutProbe("title")
                Text(detail)
                    .font(Brand.Meeting.cardDetail)
                    .foregroundStyle(Brand.Color.textSecondary)
                    // ADR 0017 D56
                    .lineLimit(3)
                    .layoutProbe("detail")
            }
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: Brand.Meeting.cardButtonGap) { controls }
        }
        .padding(.horizontal, Brand.Meeting.padding)
        .padding(.top, Brand.Meeting.padding)
        .padding(.bottom, Brand.Meeting.cardPaddingBottom)
        .frame(width: Brand.Meeting.askWidth)
        // ADR 0013 D285
        .layoutProbe("card")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}
