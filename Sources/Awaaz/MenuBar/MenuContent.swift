import AppKit
import AwaazCore
import AwaazHotkey
import AwaazParakeet
import KeyboardShortcuts
import SwiftUI

// ADR 0011 D172
struct MenuContent: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let _ = BenchCount.hit("MenuContent")
        Text(statusLine)

        if appState.permissionsMissing {
            Button("Grant Permissions...") {
                appState.showPermissions()
            }
        } else if appState.isPaused {
            Button("Resume Listening") {
                appState.isPaused = false
            }
        } else {
            Button("Pause Listening") {
                appState.isPaused = true
            }
        }

        meeting

        if let last = appState.history.rows.first {
            Divider()
            lastTake(last)
        }

        Divider()

        Button("Takes...") {
            show(.takes)
        }
        Button("Settings...") {
            show(.settings)
        }
        .keyboardShortcut(",")

        Divider()

        if AppState.hasLab {
            previewLab
            Divider()
        }

        if !PreviewPanel.capturableForRecording {
            Toggle(
                "Show Pill in Screenshots",
                isOn: Binding(
                    get: { appState.pillInScreenshots }, set: { appState.pillInScreenshots = $0 }))
            Divider()
        }

        if showsDebugItems {
            Button("Preview: Next State (debug)") {
                appState.cyclePreviewDemo()
            }
            Divider()
        }

        Button("Quit awaaz") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    // ADR 0011 D359
    @ViewBuilder private var meeting: some View {
        let menu = MeetingMenu(
            phase: appState.meetings.phase, callApps: appState.callApps,
            byHand: appState.frontApp.start, failure: appState.meetings.failure,
            calendar: appState.calendarAccess,
            hasMeetings: appState.transcripts.hasMeetings, now: appState.menuOpenedAt,
            title: appState.meetings.eventTitle, callUnheard: appState.meetings.callUnheard)
        if !menu.items.isEmpty {
            Divider()
            ForEach(Array(menu.items.enumerated()), id: \.offset) { _, item in
                switch item {
                case .line(let text):
                    Text(text)
                case .record(let app):
                    Button(MeetingMenu.recordTitle(app)) {
                        Task.immediate { await appState.record(app) }
                    }
                case .recordByHand(let start):
                    Button(MeetingMenu.recordTitle(start)) {
                        Task.immediate { await appState.record(start) }
                    }
                case .audioSettings:
                    Button(MeetingMenu.audioSettingsTitle) {
                        appState.meetings.openAudioSettings()
                    }
                case .microphoneSettings:
                    Button(MeetingMenu.microphoneSettingsTitle) {
                        appState.meetings.openMicrophoneSettings()
                    }
                case .stop:
                    Button(MeetingMenu.stopTitle) {
                        Task.immediate { await appState.stopRecording() }
                    }
                case .useCalendar:
                    Button(MeetingMenu.calendarTitle) {
                        Task.immediate {
                            await appState.askForCalendar()
                            // ADR 0017 D68
                            appState.openCalendarSettings()
                        }
                    }
                }
            }
        }
    }

    // ADR 0010 D58
    @ViewBuilder private var previewLab: some View {
        Toggle(
            "Paste Takes",
            isOn: Binding(get: { appState.pastesTakes }, set: { appState.pastesTakes = $0 }))
    }

    @ViewBuilder private func lastTake(_ row: HistoryRow) -> some View {
        let summary = LastTakeSummary(row)
        Section {
            Text(summary.firstLine)
            Button("Copy") {
                appState.coordinator.copyLastTake()
            }
            .globalKeyboardShortcut(.copyLastTake)
            // ADR 0010 D98
            Button("Undo Last Take") {
                Task.immediate { await appState.coordinator.undoLastTake() }
            }
            .globalKeyboardShortcut(.undoLastTake)
            .disabled(!appState.coordinator.canUndo)
            Button("Fix a Word...") {
                appState.history.focusText(of: row.id)
                show(.takes)
            }
        } header: {
            Text(summary.header)
        }
    }

    // ADR 0010 D59
    private var showsDebugItems: Bool {
        appState.optionHeldAtMenuOpen || NSEvent.modifierFlags.contains(.option)
    }

    private var statusLine: String {
        if appState.permissionsMissing {
            return "Permissions needed"
        }
        // ADR 0001 D76
        if appState.coordinator.line.recognizerStuck {
            return "Speech engine stuck. Quit and reopen Awaaz."
        }
        if let error = appState.errorMessage {
            return error
        }
        switch appState.englishModel {
        case .preparing: return "Preparing English model"
        case .failed: return "English model failed to load"
        case .ready, nil: break
        }
        return appState.settings.hotkey.menuStatus(toggles: appState.settings.tapsToToggle)
    }

    // ADR 0010 D60
    private func show(_ page: Page) {
        appState.page = page
        WindowFront.openMain()
    }
}
