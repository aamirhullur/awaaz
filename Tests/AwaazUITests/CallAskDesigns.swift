import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Call ask designs")
    struct CallAskDesigns {
        static let width: CGFloat = 340

        static var parleyIcon: NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
                let shape = NSBezierPath(
                    roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14)
                NSColor(srgbRed: 0.29, green: 0.12, blue: 0.36, alpha: 1).setFill()
                shape.fill()
                let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 20, dy: 20))
                NSColor(srgbRed: 0.96, green: 0.76, blue: 0.27, alpha: 1).setFill()
                dot.fill()
                return true
            }
        }

        struct Icon: View {
            let image: NSImage?
            var size: CGFloat = 28

            var body: some View {
                Group {
                    if let image {
                        Image(nsImage: image).resizable()
                    } else {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Brand.Color.selection)
                            .overlay {
                                Image(systemName: Brand.Symbol.meetingFallbackApp)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Brand.Color.textSecondary)
                            }
                    }
                }
                .frame(width: size, height: size)
            }
        }

        struct Close: View {
            var body: some View {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Brand.Color.textSecondary)
                    .frame(width: 20, height: 20)
                    .background(Brand.Color.selection, in: Circle())
            }
        }

        struct Dot: View {
            var body: some View {
                Circle().fill(Color.red).frame(width: 7, height: 7)
            }
        }

        struct PillAsk: View {
            let call: String
            let icon: NSImage?

            var body: some View {
                HStack(spacing: 10) {
                    Icon(image: icon, size: 22)
                    Text("Keep \(call) as text?")
                        .font(Brand.Meeting.title)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .lineLimit(1)
                    Text("No audio")
                        .font(Brand.Meeting.cardDetail)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .fixedSize()
                    Spacer(minLength: 6)
                    Button("Keep") {}
                        .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small)).fixedSize()
                    Close()
                }
                .padding(.horizontal, 12)
                .frame(width: width, height: 44)
            }
        }

        struct PillNotice: View {
            let call: String
            let icon: NSImage?

            var body: some View {
                HStack(spacing: 10) {
                    Icon(image: icon, size: 22)
                    Dot()
                    Text("Keeping \(call) as text")
                        .font(Brand.Meeting.title)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Button("Stop") {}
                        .buttonStyle(AwaazButtonStyle(kind: .secondary, size: .small)).fixedSize()
                }
                .padding(.horizontal, 12)
                .frame(width: width, height: 44)
            }
        }

        struct Card<Controls: View>: View {
            let icon: NSImage?
            let title: String
            let detail: String
            var live = false
            @ViewBuilder let controls: Controls

            var body: some View {
                HStack(spacing: 10) {
                    Icon(image: icon)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if live { Dot() }
                            Text(title)
                                .font(Brand.Meeting.title)
                                .foregroundStyle(Brand.Color.textPrimary)
                        }
                        Text(detail)
                            .font(Brand.Meeting.cardDetail)
                            .foregroundStyle(Brand.Color.textSecondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    controls
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .frame(width: width)
            }
        }

        struct TwoAnswers: View {
            let title: String
            let rule: String
            let icon: NSImage?

            var body: some View {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Icon(image: icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(Brand.Meeting.title)
                                .foregroundStyle(Brand.Color.textPrimary)
                            Text("Text only, no audio.")
                                .font(Brand.Meeting.cardDetail)
                                .foregroundStyle(Brand.Color.textSecondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Close()
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Just this one") {}
                            .buttonStyle(AwaazButtonStyle(kind: .secondary, size: .small))
                            .fixedSize()
                        Button("Always for \(rule)") {}
                            .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                            .fixedSize()
                    }
                }
                .padding(12)
                .frame(width: width)
            }
        }

        static func framed(_ view: some View) -> some View {
            view.meetingSurface(radius: Brand.Meeting.radius).padding(12)
        }

        @Test func optionA() {
            Snapshots.assertScreens(
                Self.framed(PillAsk(call: "Slack huddle", icon: Self.parleyIcon)),
                size: .width(Self.width + 24), named: "a-ask")
            Snapshots.assertScreens(
                Self.framed(PillNotice(call: "Slack huddle", icon: Self.parleyIcon)),
                size: .width(Self.width + 24), named: "a-notice")
        }

        @Test func optionB() {
            Snapshots.assertScreens(
                Self.framed(
                    Card(
                        icon: Self.parleyIcon, title: "Keep this Slack huddle as text?",
                        detail: "Text only, no audio. Next time it keeps on its own."
                    ) {
                        Button("Keep") {}
                            .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                            .fixedSize()
                        Close()
                    }),
                size: .width(Self.width + 24), named: "b-ask")
            Snapshots.assertScreens(
                Self.framed(
                    Card(
                        icon: Self.parleyIcon, title: "Keeping Slack huddle as text",
                        detail: "Text only, no audio.", live: true
                    ) {
                        Button("Stop") {}
                            .buttonStyle(AwaazButtonStyle(kind: .secondary, size: .small))
                            .fixedSize()
                    }),
                size: .width(Self.width + 24), named: "b-notice")
        }

        @Test func optionC() {
            Snapshots.assertScreens(
                Self.framed(
                    TwoAnswers(
                        title: "Keep this Slack huddle as text?", rule: "Slack",
                        icon: Self.parleyIcon)),
                size: .width(Self.width + 24), named: "c-ask")
        }
    }
}
