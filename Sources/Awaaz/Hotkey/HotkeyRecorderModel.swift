import AppKit
import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import Observation

// ADR 0004 D9
@Observable
final class HotkeyRecorderModel {
    private(set) var isRecording = false
    private(set) var problem: String?
    var held: Set<Hotkey.ModifierKey> {
        capture.held
    }

    private var capture = HotkeyCapture()
    @ObservationIgnored private var monitor: Any?
    // ADR 0004 D10
    @ObservationIgnored private var resignObserver: (any NSObjectProtocol)?
    @ObservationIgnored private weak var appState: AppState?
    @ObservationIgnored private var resumesHotkey = false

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

    static func conflict(of hotkey: Hotkey) -> String? {
        guard let shortcut = hotkey.shortcut else { return nil }
        let own: [(KeyboardShortcuts.Name, String)] = [
            (.rawMode, "Raw mode"), (.undoLastTake, "Undo last take"),
            (.copyLastTake, "Copy last take"), (.markMeeting, "Mark"),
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
