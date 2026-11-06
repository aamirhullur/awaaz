import AppKit
import AwaazCore
import AwaazHotkey
import AwaazParakeet
import KeyboardShortcuts
import SwiftUI

/// The menu behind the menu bar icon: a status line, the listening toggle, the last take with
/// Copy, Undo Last Take and Fix a Word, Takes and Settings, Quit. No item carries an icon, so
/// every title sits in one column.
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

    /// Awaaz Dev's lab, from the next take. Awaaz has no lab.
    @ViewBuilder private var previewLab: some View {
        Toggle(
            "Paste Takes",
            isOn: Binding(get: { appState.pastesTakes }, set: { appState.pastesTakes = $0 }))
    }

    /// The newest take: when and where it went, its first line, and what can be done with it.
    @ViewBuilder private func lastTake(_ row: HistoryRow) -> some View {
        let summary = LastTakeSummary(row)
        Section {
            Text(summary.firstLine)
            Button("Copy") {
                appState.coordinator.copyLastTake()
            }
            .globalKeyboardShortcut(.copyLastTake)
            Button("Undo Last Take") {
                // Focus goes back to the app the text went to once the menu has closed.
                Task {
                    try? await Task.sleep(for: Self.menuCloseDelay)
                    appState.coordinator.undoLastTake()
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

    /// The debug item shows only while Option was held as the menu opened. The body reads the
    /// flag the app refreshes at every menu opening, so it is built again then; the modifier
    /// flags are read here as well for a menu built while Option is down.
    private var showsDebugItems: Bool {
        appState.optionHeldAtMenuOpen || NSEvent.modifierFlags.contains(.option)
    }

    /// The disabled first line: the hotkey to hold, the current error, or the permissions nudge.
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

    /// How long Undo Last Take waits after its menu item, for the menu to close.
    private static let menuCloseDelay: Duration = .milliseconds(150)

    /// Opens the window on `page`, in front: a menu bar only app has no dock icon to do it, and
    /// a window opened without the ordering step stayed behind the active app now and then.
    private func show(_ page: Page) {
        WindowFront.show(page, in: appState, with: openWindow)
    }
}
