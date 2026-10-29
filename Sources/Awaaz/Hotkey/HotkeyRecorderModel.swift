import AppKit
import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import Observation

/// Records a new push-to-talk key from the window's own key events, for Settings and the key
/// step. The hotkey tap stops while it records, so pressing the old key never starts a take, and
/// every key pressed goes to the recording, not to the window.
@Observable
final class HotkeyRecorderModel {
    /// Whether keys pressed now are being recorded.
    private(set) var isRecording = false
    /// Why the last key pressed cannot be the hotkey, until the next one.
    private(set) var problem: String?
    /// The modifier keys down right now while recording.
    var held: Set<Hotkey.ModifierKey> {
        capture.held
    }

    private var capture = HotkeyCapture()
    @ObservationIgnored private var monitor: Any?
    /// Ends recording when the app goes to the background, so the hotkey never stays off.
    @ObservationIgnored private var resignObserver: (any NSObjectProtocol)?
    @ObservationIgnored private weak var appState: AppState?
    /// Whether the hotkey tap was running when recording began, so it starts again after.
    @ObservationIgnored private var resumesHotkey = false

    /// Starts recording into `appState`'s settings, or stops when it already is.
    func toggle(in appState: AppState) {
        isRecording ? stop() : start(in: appState)
    }

    func start(in appState: AppState) {
        guard !isRecording else { return }
        self.appState = appState
        capture = HotkeyCapture()
        problem = nil
        isRecording = true
        resumesHotkey = appState.coordinator.isHotkeyActive
        appState.coordinator.stopHotkey()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) {
            [weak self] event in
            guard let self else { return event }
            handle(event)
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    /// Ends recording, the key as it was unless one was just recorded.
    func stop() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        isRecording = false
        capture = HotkeyCapture()
        if resumesHotkey { appState?.coordinator.startHotkey() }
        resumesHotkey = false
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
            if let reason = Self.conflict(of: hotkey) {
                problem = reason
                return
            }
            problem = nil
            appState?.settings.hotkey = hotkey
            stop()
        }
    }

    /// Why `hotkey` cannot start takes: macOS or another of the app's shortcuts has it.
    static func conflict(of hotkey: Hotkey) -> String? {
        guard let shortcut = hotkey.shortcut else { return nil }
        let own: [(KeyboardShortcuts.Name, String)] = [
            (.rawMode, "Raw mode"), (.undoLastTake, "Undo last take"),
            (.copyLastTake, "Copy last take"),
        ]
        if let (_, title) = own.first(where: {
            KeyboardShortcuts.getShortcut(for: $0.0) == shortcut
        }) {
            return "\(hotkey.name) is already the \(title) shortcut."
        }
        if shortcut.isTakenBySystem {
            return "macOS already uses \(hotkey.name)."
        }
        return nil
    }
}
