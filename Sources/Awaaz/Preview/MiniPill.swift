import AwaazCore
import SwiftUI

/// The pill at the bottom of the sidebar: the same trace and caret you see when you speak, small,
/// as the app's status. Ready with the hotkey to hold, Listening and Writing while a take runs
/// (the trace live from the microphone), Paused, or the permissions nudge. A click pauses or
/// resumes listening, or opens the first launch window when a grant is missing.
struct MiniPill: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let status = MiniPillStatus(
            isPaused: appState.isPaused, permissionsMissing: appState.permissionsMissing,
            activity: appState.coordinator.activity)
        let hint = status.hint(
            keyName: appState.settings.hotkey.keyName, toggles: appState.settings.tapsToToggle)
        Button {
            click(status.click)
        } label: {
            HStack(spacing: Brand.MiniPill.gap) {
                trace(status)
                    .layoutProbe("indicator")
                VStack(alignment: .leading, spacing: 0) {
                    Text(status.title)
                        .font(Brand.MiniPill.title)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .layoutProbe("title")
                    Text(hint)
                        .font(Brand.MiniPill.hint)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .layoutProbe("hint")
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(Brand.MiniPill.padding)
            .layoutProbe("card")
            .background(Brand.Color.surfaceElevated, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Brand.Color.separator, lineWidth: Brand.MiniPill.edgeWidth)
            }
            .background {
                Capsule()
                    .fill(Brand.Color.well)
                    .padding(-Brand.MiniPill.ringWidth)
                    .shadow(
                        color: .black.opacity(Brand.MiniPill.shadowOpacity),
                        radius: Brand.MiniPill.shadowRadius, y: Brand.MiniPill.shadowOffset)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(MiniPillButtonStyle())
        .disabled(status.click == .none)
        .padding(.horizontal, Brand.MiniPill.ringWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("awaaz, \(status.title)")
        .accessibilityValue(hint)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("pill.mini")
        // The children are ignored for one label, which drops the button's press; put it back.
        .accessibilityAction { click(status.click) }
        .help(help(status.click))
    }

    /// The trace from the microphone while a take is live, a still burst while ready, and a
    /// line at rest otherwise.
    private func trace(_ status: MiniPillStatus) -> some View {
        let live = status == .listening || status == .writing
        let levels =
            live
            ? appState.preview.levels
            : LevelHistory(
                settled: status == .ready
                    ? Brand.MiniPill.readyLevels
                    : Array(
                        repeating: LevelHistory.silence, count: Brand.MiniPill.readyLevels.count))
        return TraceView(
            levels: levels, style: status.traceStyle, slotWidth: Brand.MiniPill.traceWidth,
            isRunning: live
        )
        .accessibilityHidden(true)
    }

    private func click(_ click: MiniPillStatus.Click) {
        switch click {
        case .pause: appState.isPaused = true
        case .resume: appState.isPaused = false
        case .grantPermissions: appState.showPermissions()
        case .none: break
        }
    }

    private func help(_ click: MiniPillStatus.Click) -> String {
        switch click {
        case .pause: "Pause listening: the hotkey does nothing until you click again"
        case .resume: "Resume listening"
        case .grantPermissions: "Grant the permissions awaaz needs"
        case .none: ""
        }
    }
}

/// The pill's press: a slight shrink, ease-out over 120 ms, and nothing under Reduce Motion.
private struct MiniPillButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !reduceMotion
        configuration.label
            .scaleEffect(pressed ? Brand.MiniPill.pressedScale : 1)
            .animation(reduceMotion ? nil : Brand.MiniPill.press, value: pressed)
    }
}
