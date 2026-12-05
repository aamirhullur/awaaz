import AppKit
import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import SwiftUI

// ADR 0010 D25
final class AwaazStatusItem: NSObject {
    struct Look: Equatable {
        let status: AppStatus
        let meeting: MeetingStatusLabel.State?
        let isOpen: Bool
        let isVisible: Bool

        // ADR 0011 D375
        init(_ appState: AppState, isOpen: Bool = false) {
            let meetings = appState.meetings
            status = appState.status
            meeting =
                if case .recording = meetings.phase {
                    meetings.isPaused
                        ? .paused(minute: meetings.minute) : .recording(minute: meetings.minute)
                } else {
                    nil
                }
            self.isOpen = isOpen && meeting != nil
            isVisible = appState.presence.showsInMenuBar || meeting != nil
        }
    }

    private let appState: AppState
    private let item: NSStatusItem
    private let menu: NSMenu
    private let label = LabelHost(rootView: MeetingStatusLabel(state: .recording(minute: 0)))
    private var shown: Look?
    private var panel: MeetingWindow?
    private var tag: MeetingWindow?
    private var lifting: MeetingWindow?
    private let saved: SavedCards
    private var menuTracking = false
    private var tagMinute: Int?
    private var menuDuringCall = false
    private var marks = false

    init(appState: AppState) {
        self.appState = appState
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSHostingMenu(rootView: MenuContent().environment(appState))
        saved = SavedCards(meetings: appState.meetings)
        super.init()
        if let button = item.button {
            label.isHidden = true
            label.frame = button.bounds
            label.autoresizingMask = [.width, .height]
            button.addSubview(label)
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        // ADR 0013 D14
        if !E2EMode.isActive {
            KeyboardShortcuts.disable(.markMeeting)
            KeyboardShortcuts.onKeyDown(for: .markMeeting) { [weak self] in self?.mark() }
        }
        appState.meetings.takeBegins = { [weak self] in self?.giveWayToTake() }
        wireSaved()
        observe()
    }

    private func observe() {
        withObservationTracking {
            apply()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func apply() {
        let meetings = appState.meetings
        let look = Look(appState, isOpen: panel != nil)
        show(look)
        // ADR 0011 D375
        if !menuDuringCall {
            item.menu = look.meeting == nil ? menu : nil
        }
        if look.meeting == nil { closePanel() }
        allowMark(meetings.canMark)
        showTag(meetings.markedMinute)
    }

    private func show(_ look: Look) {
        guard look != shown, let button = item.button else { return }
        shown = look
        item.isVisible = look.isVisible
        if let meeting = look.meeting {
            button.image = nil
            button.title = ""
            label.rootView = MeetingStatusLabel(state: meeting, isOpen: look.isOpen)
            label.isHidden = false
            item.length = ceil(label.fittingSize.width)
            button.setAccessibilityLabel(meeting.accessibilityLabel)
        } else {
            label.isHidden = true
            item.length = NSStatusItem.variableLength
            button.image = look.status.menuBarImage
            // ADR 0011 D171
            button.title = AppFlavor.current == .dev ? "DEV" : ""
            button.imagePosition = AppFlavor.current == .dev ? .imageLeading : .imageOnly
            button.setAccessibilityLabel(look.status.accessibilityLabel)
        }
    }

    // ADR 0004 D86
    private func allowMark(_ allowed: Bool) {
        guard allowed != marks, !E2EMode.isActive else { return }
        marks = allowed
        if allowed {
            KeyboardShortcuts.enable(.markMeeting)
        } else {
            KeyboardShortcuts.disable(.markMeeting)
        }
    }

    @objc private func clicked() {
        guard case .recording = appState.meetings.phase else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if panel == nil {
            openPanel()
        } else {
            closePanel()
        }
    }

    // ADR 0011 D375
    private func showMenu() {
        closePanel()
        guard let button = item.button else { return }
        menuDuringCall = true
        item.menu = menu
        button.performClick(nil)
        menuDuringCall = false
        if case .recording = appState.meetings.phase {
            item.menu = nil
        }
    }

    private func openPanel() {
        // ADR 0011 D382
        guard case .recording(let recording) = appState.meetings.phase,
            !appState.coordinator.hasTakeInFlight
        else { return }
        let window = MeetingWindow(reach: .keys)
        let actions = MeetingPanelContent.Actions(
            mark: { [weak self] in self?.mark() },
            pause: { [weak self] in self?.togglePause() },
            end: { [weak self] in self?.end() },
            menu: { [weak self] in
                Task { @MainActor in self?.showMenu() }
            })
        let content = LivePanel(
            meetings: appState.meetings, recording: recording,
            appIcon: NSRunningApplication.runningApplications(
                withBundleIdentifier: recording.appBundleID
            ).first?.icon,
            markKeys: Self.markKeys, actions: actions)
        let host = NSHostingView(rootView: content.meetingSurface(radius: Brand.Meeting.radius))
        // ADR 0011 D380
        host.sizingOptions = [.intrinsicContentSize]
        window.contentView = host
        // ADR 0011 D378
        window.initialFirstResponder = host
        window.closes = { [weak self, weak window] in
            guard let window, self?.panel === window else { return }
            self?.closePanel()
        }
        panel = window
        show(Look(appState, isOpen: true))
        place(window, size: host.fittingSize)
        window.drop()
        window.makeKeyAndOrderFront(nil)
    }

    private func closePanel(then done: @escaping @MainActor () -> Void = {}) {
        guard let window = panel else { return done() }
        panel = nil
        show(Look(appState))
        lifting = window
        window.lift { [weak self, weak window] in
            if let self, lifting === window {
                lifting = nil
                showTag(appState.meetings.markedMinute)
            }
            done()
        }
    }

    // ADR 0011 D382
    private func giveWayToTake() {
        lifting?.vanish()
        guard let window = panel else { return }
        panel = nil
        show(Look(appState))
        window.vanish()
    }

    private func togglePause() {
        let meetings = appState.meetings
        if meetings.isPaused {
            meetings.resume()
        } else {
            meetings.pause()
        }
    }

    // ADR 0011 D378
    private func end() {
        closePanel { [appState] in
            Task.immediate { await appState.stopRecording() }
        }
    }

    private func mark() {
        guard appState.meetings.canMark else { return }
        closePanel()
        Task.immediate { await appState.meetings.mark() }
    }

    // ADR 0011 D386
    private func wireSaved() {
        saved.settleItem = { [weak self] in
            self?.apply()
            self?.item.button?.window?.layoutIfNeeded()
        }
        saved.open = { [appState] in appState.openMeeting($0) }
        saved.card.place = { [weak self] in self?.hang(size: $0) }
        saved.card.highlight = { [weak self] on in
            guard let self, !menuTracking else { return }
            item.button?.highlight(on)
        }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(menuBegins), name: NSMenu.didBeginTrackingNotification,
            object: menu)
        center.addObserver(
            self, selector: #selector(menuEnds), name: NSMenu.didEndTrackingNotification,
            object: menu)
        guard let window = item.button?.window else { return }
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            center.addObserver(self, selector: #selector(itemMoves), name: name, object: window)
        }
    }

    @objc private func itemMoves() {
        saved.card.follow()
    }

    @objc private func menuBegins() {
        menuTracking = true
        saved.menuOpens()
    }

    @objc private func menuEnds() {
        menuTracking = false
    }

    // ADR 0011 D379
    private func showTag(_ minute: Int?) {
        let wanted = lifting == nil ? minute : nil
        guard wanted != tagMinute else { return }
        tagMinute = wanted
        if let window = tag, wanted == nil {
            tag = nil
            window.lift {}
            return
        }
        guard let wanted else { return }
        let window = tag ?? MeetingWindow(reach: .none)
        let host = NSHostingView(
            rootView: MeetingMarkTag(minute: wanted).meetingSurface(radius: Brand.Meeting.tagRadius)
        )
        window.contentView = host
        place(window, size: host.fittingSize)
        if tag == nil {
            tag = window
            window.drop()
            window.orderFrontRegardless()
        }
    }

    // ADR 0011 D380
    private func place(_ window: MeetingWindow, size: NSSize) {
        if let place = hang(size: size) { window.rest = place.rest }
    }

    // ADR 0011 D380
    private func hang(size: NSSize) -> DropCard.Place? {
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return nil }
        let visible = screen.visibleFrame
        let margin = Brand.Meeting.screenMargin
        let anchor = buttonFrame
        let center = anchor?.midX ?? visible.maxX - margin - size.width / 2
        let x = min(
            max(center - size.width / 2, visible.minX + margin),
            visible.maxX - size.width - margin)
        let top = min(anchor?.minY ?? visible.maxY, visible.maxY)
        return DropCard.Place(
            rest: NSRect(
                x: x.rounded(), y: (top - Brand.Meeting.hangGap - size.height).rounded(),
                width: size.width, height: size.height),
            underItem: anchor != nil)
    }

    private var buttonFrame: NSRect? {
        guard item.isVisible, let button = item.button, let window = button.window,
            window.occlusionState.contains(.visible)
        else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private static var markKeys: MarkKeys {
        guard let shortcut = KeyboardShortcuts.getShortcut(for: .markMeeting) else {
            return .standard
        }
        let modifiers: [(NSEvent.ModifierFlags, Hotkey.Modifier)] = [
            (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
        ]
        return MarkKeys(
            faces: modifiers.filter { shortcut.modifiers.contains($0.0) }.map(\.1.face)
                + [KeyCapFace(symbol: nil, label: "M", spoken: "M")])
    }

    private final class LabelHost: NSHostingView<MeetingStatusLabel> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct LivePanel: View {
    let meetings: MeetingCoordinator
    let recording: MeetingCoordinator.Recording
    let appIcon: NSImage?
    let markKeys: MarkKeys
    let actions: MeetingPanelContent.Actions

    var body: some View {
        MeetingPanelContent(
            appName: recording.appName, appIcon: appIcon, minute: meetings.minute,
            isPaused: meetings.isPaused, excerpt: meetings.excerpt, markKeys: markKeys,
            actions: actions
        )
    }
}
