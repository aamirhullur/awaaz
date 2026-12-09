import SwiftUI

// ADR 0011 D398
struct MeetingStartButton: View {
    enum Arrangement {
        case sideBySide
        case stacked
    }

    let arrangement: Arrangement

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let control = MeetingStartControl(
            phase: appState.meetings.phase, callApps: appState.callApps,
            byHand: appState.frontApp.start, failure: appState.meetings.failure,
            minute: appState.meetings.minute)
        VStack(alignment: .trailing, spacing: Brand.PageHeader.subtitleGap) {
            starts(control)
            Text(control.line)
                .font(Brand.PageHeader.subtitle)
                .foregroundStyle(Brand.Color.textSecondary)
                .lineLimit(1)
                .accessibilityIdentifier("meetings.recordLine")
            // ADR 0017 D52
            if let failure = control.failure {
                Text(failure)
                    .font(Brand.PageHeader.subtitle)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(1)
                    .accessibilityIdentifier("meetings.recordFailure")
            }
            if control.opensMicrophoneSettings {
                Button(MeetingMenu.microphoneSettingsTitle) {
                    appState.meetings.openMicrophoneSettings()
                }
                .buttonStyle(.awaaz)
                .help("Opens System Settings at Privacy, Microphone")
                .accessibilityIdentifier("meetings.microphoneSettings")
            }
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : Brand.Motion.fade, value: control)
    }

    @ViewBuilder private func starts(_ control: MeetingStartControl) -> some View {
        switch arrangement {
        case .sideBySide:
            HStack(spacing: Brand.PageHeader.actionsGap) { buttons(control) }
        case .stacked:
            VStack(alignment: .trailing, spacing: Brand.PageHeader.actionsGap) {
                buttons(control)
            }
        }
    }

    @ViewBuilder private func buttons(_ control: MeetingStartControl) -> some View {
        // ADR 0017 D50
        if let byHand = control.byHand {
            Button(byHand.title) {
                press(byHand.press)
            }
            .buttonStyle(.awaaz)
            .help(byHand.hint ?? "")
            .accessibilityHint(byHand.hint ?? "")
            .accessibilityIdentifier("meetings.recordByHand")
        }
        Button {
            press(control.main.press)
        } label: {
            Label(control.main.title, systemImage: Self.symbol(control.main.press))
        }
        .buttonStyle(AwaazButtonStyle(kind: control.main.press == .stop ? .secondary : .primary))
        .disabled(control.main.press == nil)
        .help(control.main.hint ?? "")
        .accessibilityHint(control.main.hint ?? "")
        .accessibilityIdentifier("meetings.record")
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
