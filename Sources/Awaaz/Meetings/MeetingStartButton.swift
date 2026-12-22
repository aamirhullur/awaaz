import SwiftUI

// ADR 0011 D398
struct MeetingStartButton: View {
    enum Arrangement {
        case sideBySide
        case stacked
    }

    let arrangement: Arrangement
    var isQuiet = false

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let control = MeetingStartControl(
            phase: appState.meetings.phase, callApps: appState.callApps,
            byHand: appState.frontApp.start, failed: appState.meetings.failed,
            minute: appState.meetings.minute)
        VStack(alignment: .trailing, spacing: Brand.PageHeader.subtitleGap) {
            starts(control)
            Text(control.line)
                .font(Brand.PageHeader.subtitle)
                .foregroundStyle(Brand.Color.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("meetings.recordLine")
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : Brand.Motion.fade, value: control)
    }

    @ViewBuilder private func starts(_ control: MeetingStartControl) -> some View {
        switch arrangement {
        case .sideBySide:
            HStack(alignment: .top, spacing: Brand.PageHeader.actionsGap) { buttons(control) }
        case .stacked:
            VStack(alignment: .trailing, spacing: Brand.PageHeader.actionsGap) {
                buttons(control)
            }
        }
    }

    @ViewBuilder private func buttons(_ control: MeetingStartControl) -> some View {
        // ADR 0017 D50
        if let byHand = control.byHand {
            column(byHand, of: control, id: "meetings.recordByHand") {
                Button(byHand.title) {
                    press(byHand.press)
                }
                .buttonStyle(.awaaz)
            }
        }
        column(control.main, of: control, id: "meetings.record") {
            Button {
                press(control.main.press)
            } label: {
                Label(control.main.title, systemImage: Self.symbol(control.main.press))
            }
            .buttonStyle(
                AwaazButtonStyle(
                    kind: isQuiet || control.main.press == .stop ? .secondary : .primary)
            )
            .disabled(control.main.press == nil)
        }
    }

    private func column<Pressable: View>(
        _ start: MeetingStartControl.Start, of control: MeetingStartControl, id: String,
        @ViewBuilder button: () -> Pressable
    ) -> some View {
        VStack(alignment: .trailing, spacing: Brand.PageHeader.subtitleGap) {
            button()
                .help(start.hint ?? "")
                .accessibilityLabel(start.title)
                .accessibilityHint(start.hint ?? "")
                .accessibilityIdentifier(id)
            // ADR 0017 D52
            if let failure = start.failure {
                Text(failure)
                    .font(Brand.PageHeader.subtitle)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(1)
                    .accessibilityIdentifier(id + "Failure")
                if control.opensMicrophoneSettings {
                    Button(MeetingMenu.microphoneSettingsTitle) {
                        appState.meetings.openMicrophoneSettings()
                    }
                    .buttonStyle(.awaaz)
                    .help("Opens System Settings at Privacy, Microphone")
                    .accessibilityIdentifier("meetings.microphoneSettings")
                }
            }
        }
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
