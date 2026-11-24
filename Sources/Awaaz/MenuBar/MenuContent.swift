import AppKit
import AwaazCore
import AwaazHotkey
import AwaazParakeet
import KeyboardShortcuts
import SwiftUI

// ADR 0011 D172
struct MenuContent: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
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
            Button("Undo Last Take") {
                Task {
                    try? await Task.sleep(for: Self.menuCloseDelay)
                    await appState.coordinator.undoLastTake()
                }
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

    private static let menuCloseDelay: Duration = .milliseconds(150)

    // ADR 0010 D60
    private func show(_ page: Page) {
        WindowFront.show(page, in: appState, with: openWindow)
    }
}
