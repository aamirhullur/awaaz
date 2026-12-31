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
        @Bindable var appState = appState
        Text(statusLine)

        if appState.permissionsMissing {
            Button("Grant Permissions...") { appState.showPermissions() }
        } else {
            let isPaused = appState.isPaused
            Button(isPaused ? "Resume Listening" : "Pause Listening") {
                appState.isPaused = !isPaused
            }
        }

        meeting

        if let last = appState.history.rows.first {
            Divider()
            lastTake(last)
        }

        Divider()

        Button("Takes...") { show(.takes) }
        Button("Settings...") { show(.settings) }
            .keyboardShortcut(",")

        Divider()

        if AppState.hasLab {
            // ADR 0010 D58
            Toggle("Paste Takes", isOn: $appState.pastesTakes)
            Divider()
        }

        if !PreviewPanel.capturableForRecording {
            Toggle("Show Pill in Screenshots", isOn: $appState.pillInScreenshots)
            Divider()
        }

        if showsDebugItems {
            Button("Preview: Next State (debug)") { appState.cyclePreviewDemo() }
            Divider()
        }

        Button("Quit awaaz") { NSApplication.shared.terminate(nil) }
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
                    button(MeetingMenu.recordTitle(app)) { await appState.record(app) }
                case .recordByHand(let start):
                    button(MeetingMenu.recordTitle(start)) { await appState.record(start) }
                case .audioSettings:
                    Button(
                        MeetingMenu.audioSettingsTitle, action: appState.meetings.openAudioSettings)
                case .microphoneSettings:
                    Button(
                        MeetingMenu.microphoneSettingsTitle,
                        action: appState.meetings.openMicrophoneSettings)
                case .stop:
                    button(MeetingMenu.stopTitle) { await appState.stopRecording() }
                case .useCalendar:
                    button(MeetingMenu.calendarTitle) {
                        await appState.askForCalendar()
                        // ADR 0017 D68
                        appState.openCalendarSettings()
                    }
                }
            }
        }
    }

    private func button(
        _ title: String, act: @escaping @MainActor () async -> Void
    ) -> some View {
        Button(title) {
            Task.immediate { await act() }
        }
    }

    private func lastTake(_ row: HistoryRow) -> some View {
        let summary = LastTakeSummary(row)
        return Section {
            Text(summary.firstLine)
            Button("Copy") { appState.coordinator.copyLastTake() }
                .globalKeyboardShortcut(.copyLastTake)
            // ADR 0010 D98
            button("Undo Last Take") { await appState.coordinator.undoLastTake() }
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
