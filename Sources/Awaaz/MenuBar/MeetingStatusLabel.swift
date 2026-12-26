import SwiftUI

// ADR 0011 D375
struct MeetingStatusLabel: View {
    enum State: Equatable {
        case recording(minute: Int)
        case paused(minute: Int)

        var minute: Int {
            switch self {
            case .recording(let minute), .paused(let minute): minute
            }
        }

        var isPaused: Bool {
            if case .paused = self { return true }
            return false
        }

        var accessibilityLabel: String {
            let minutes = minute == 1 ? "1 minute" : "\(minute) minutes"
            return isPaused
                ? "awaaz, call paused, \(minutes)" : "awaaz, recording a call, \(minutes)"
        }
    }

    let state: State
    var isOpen = false
    var flavor = AppFlavor.current

    var body: some View {
        let _ = BenchCount.hit("MeetingStatusLabel")
        HStack(spacing: Brand.Meeting.devGap) {
            face
            if flavor == .dev {
                Text("DEV").font(Brand.Meeting.dev)
            }
        }
        .fixedSize()
        .padding(.leading, Brand.Meeting.ring)
        .padding(.trailing, flavor == .dev ? Brand.Meeting.devGap : Brand.Meeting.ring)
        .background {
            // ADR 0011 D378
            if isOpen {
                Capsule()
                    .fill(Brand.Meeting.highlight)
                    .frame(height: Brand.Meeting.highlightHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityLabel)
    }

    // ADR 0011 D377
    private var face: some View {
        let paused = state.isPaused
        return HStack(spacing: Brand.Meeting.itemGap) {
            Text("\(state.minute)m")
                .font(Brand.Meeting.minutes)
                .opacity(paused ? Brand.Meeting.dimmed : 1)
            glyph(paused ? MenuBarIcon.paused : MenuBarIcon.idle)
        }
        .foregroundStyle(paused ? Color.primary : Brand.Meeting.reverseInk)
        .padding(.horizontal, Brand.Meeting.itemPadding)
        .frame(height: Brand.Meeting.capsuleHeight)
        .background {
            if !paused {
                Capsule().fill(Brand.Meeting.ink)
            }
        }
    }

    private func glyph(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .renderingMode(.template)
            .frame(width: Brand.MenuBar.iconSize, height: Brand.MenuBar.iconSize)
    }
}
