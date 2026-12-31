import AppKit
import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import Observation

// ADR 0004 D9
@Observable
final class HotkeyRecorderModel {
    private struct Recording {
        let appState: AppState
        let resumesHotkey: Bool
        let monitor: Any?
        // ADR 0004 D10
        let resigned: any NSObjectProtocol
    }

    private(set) var problem: String?
    private var recording: Recording?
    private var capture = HotkeyCapture()

    var isRecording: Bool { recording != nil }
    var held: Set<Hotkey.ModifierKey> { capture.held }

    func toggle(in appState: AppState) {
        guard recording == nil else { return stop() }
        capture = HotkeyCapture()
        problem = nil
        let resumesHotkey = appState.coordinator.isHotkeyActive
        appState.coordinator.stopHotkey()
        recording = Recording(
            appState: appState, resumesHotkey: resumesHotkey,
            monitor: NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) {
                [weak self] event in
                guard let self else { return event }
                handle(event)
                return nil
            },
            resigned: NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            })
    }

    func stop() {
        guard let recording else { return }
        self.recording = nil
        capture = HotkeyCapture()
        if let monitor = recording.monitor { NSEvent.removeMonitor(monitor) }
        NotificationCenter.default.removeObserver(recording.resigned)
        if recording.resumesHotkey { recording.appState.coordinator.startHotkey() }
    }

    private func handle(_ event: NSEvent) {
        let outcome: HotkeyCapture.Outcome
        switch event.type {
        case .flagsChanged:
            outcome = capture.flagsChanged(UInt64(event.modifierFlags.rawValue))
        case .keyDown where !event.isARepeat:
            let keyCode = Int(event.keyCode)
            let printed = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
            let key =
                HotkeyCapture.specialName(keyCode: keyCode)
                ?? (printed.isEmpty ? "Key \(keyCode)" : printed)
            outcome = capture.keyDown(
                keyCode: keyCode, key: key, modifiers: Hotkey.Modifier.held(in: event.modifierFlags)
            )
        default:
            return
        }
        switch outcome {
        case .recording:
            break
        case .cancelled:
            stop()
        case .rejected(let reason):
            problem = reason
        case .recorded(let hotkey):
            problem = Self.conflict(of: hotkey)
            guard problem == nil else { return }
            recording?.appState.settings.hotkey = hotkey
            stop()
        }
    }

    static func conflict(of hotkey: Hotkey) -> String? {
        guard let shortcut = hotkey.shortcut else { return nil }
        let own: [(KeyboardShortcuts.Name, String)] = [
            (.rawMode, "Raw mode"), (.undoLastTake, "Undo last take"),
            (.copyLastTake, "Copy last take"), (.markMeeting, "Mark"),
        ]
        for (name, title) in own where KeyboardShortcuts.getShortcut(for: name) == shortcut {
            return "\(hotkey.name) is already the \(title) shortcut."
        }
        return shortcut.isTakenBySystem ? "macOS already uses \(hotkey.name)." : nil
    }
}
