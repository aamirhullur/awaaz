import SwiftUI

// ADR 0011 D398
struct MeetingStartButton: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let control = MeetingStartControl(
            phase: appState.meetings.phase, callApps: appState.callApps,
            byHand: appState.frontApp.start, failure: appState.meetings.failure,
            minute: appState.meetings.minute)
        VStack(alignment: .trailing, spacing: Brand.PageHeader.subtitleGap) {
            HStack(spacing: Brand.PageHeader.actionsGap) {
                if control.opensMicrophoneSettings {
                    Button(MeetingMenu.microphoneSettingsTitle) {
                        appState.meetings.openMicrophoneSettings()
                    }
                    .buttonStyle(.awaaz)
                    .accessibilityIdentifier("meetings.microphoneSettings")
                }
                Button {
                    press(control.press)
                } label: {
                    Label(control.title, systemImage: Self.symbol(control.press))
                }
                .buttonStyle(AwaazButtonStyle(kind: control.press == .stop ? .secondary : .primary))
                .disabled(control.press == nil)
                .accessibilityIdentifier("meetings.record")
            }
            Text(control.line)
                .font(Brand.PageHeader.subtitle)
                .foregroundStyle(
                    control.failed ? Brand.Color.danger : Brand.Color.textSecondary
                )
                .lineLimit(1)
                .accessibilityIdentifier("meetings.recordLine")
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : Brand.Motion.fade, value: control)
    }

    private func press(_ press: MeetingStartControl.Press?) {
        switch press {
        case .record(let app): Task.immediate { await appState.record(app) }
        case .recordByHand(let start): Task.immediate { await appState.record(start) }
        case .stop: Task.immediate { await appState.stopRecording() }
        case nil: break
        }
    }

    private static func symbol(_ press: MeetingStartControl.Press?) -> String {
        press == .stop ? Brand.Symbol.stopRecording : Brand.Symbol.record
    }
}
