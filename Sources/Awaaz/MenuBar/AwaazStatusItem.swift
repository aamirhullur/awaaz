import AppKit
import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import QuartzCore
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
    private let asks: AskCards
    private let anchor: CardAnchor
    private var tagMinute: Int?
    private var menuDuringCall = false
    private var benchOpened = 0.0
    private var marks = false
    private var settlingEdge: CGFloat?

    init(appState: AppState) {
        self.appState = appState
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSHostingMenu(rootView: MenuContent().environment(appState))
        self.item = item
        self.menu = menu
        saved = SavedCards(meetings: appState.meetings)
        asks = AskCards(watcher: appState.callWatcher, card: saved.card)
        anchor = CardAnchor(menu: menu) { [weak item] in item?.button?.window }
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
        BenchCount.hit("StatusItem.apply")
        let meetings = appState.meetings
        let look = Look(appState, isOpen: panel != nil)
        show(look)
        // ADR 0011 D375
        if !menuDuringCall {
            item.menu = look.meeting == nil ? menu : nil
        }
        if look.meeting == nil {
            closePanel()
            // ADR 0017 D56
            asks.endNotice()
        }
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
    // ADR 0012 D69
    private func showMenu() {
        ModalLoop.click { [weak self] in
            guard let self, let button = item.button else { return nil }
            closePanel()
            menuDuringCall = true
            item.menu = menu
            return button
        } then: { [weak self] in
            guard let self else { return }
            menuDuringCall = false
            if case .recording = appState.meetings.phase {
                item.menu = nil
            }
        }
    }

    func benchMenu(_ seconds: Double, _ done: @escaping @MainActor (_ opened: Double) -> Void) {
        let asked = CACurrentMediaTime()
        benchOpened = 0
        let token = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: menu, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.benchOpened = (CACurrentMediaTime() - asked) * 1000
            }
        }
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.menu.cancelTracking() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ModalLoop.click { [weak self] in
            self?.item.button
        } then: { [weak self] in
            NotificationCenter.default.removeObserver(token)
            timer.invalidate()
            done(self?.benchOpened ?? 0)
        }
    }

    func benchPanel() {
        if panel == nil { openPanel() } else { closePanel() }
    }

    private func openPanel() {
        // ADR 0011 D382
        guard case .recording(let recording) = appState.meetings.phase,
            !appState.coordinator.hasTakeInFlight
        else { return }
        // ADR 0017 D56
        asks.endNotice()
        let window = MeetingWindow(reach: .keys)
        let actions = MeetingPanelContent.Actions(
            mark: { [weak self] in self?.mark() },
            pause: { [weak self] in self?.togglePause() },
            end: { [weak self] in self?.end() },
            menu: { [weak self] in self?.showMenu() },
            audioSettings: { [weak self] in self?.appState.meetings.openAudioSettings() })
        let content = LivePanel(
            meetings: appState.meetings, recording: recording,
            appIcon: recording.appBundleID.flatMap {
                NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.icon
            },
            markKeys: Self.markKeys, actions: actions,
            resized: { [weak self, weak window] in
                Task { @MainActor in
                    guard let window else { return }
                    self?.rehang(window)
                }
            })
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

    // ADR 0011 D380
    private func rehang(_ window: MeetingWindow) {
        guard panel === window, let host = window.contentView else { return }
        place(window, size: host.fittingSize)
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
            guard let self else { return }
            settlingEdge = spot?.window.maxX
            apply()
            item.button?.window?.layoutIfNeeded()
        }
        saved.open = { [appState] in appState.openMeeting($0) }
        saved.card.place = { [weak self] size in
            guard let self else { return nil }
            defer { settlingEdge = nil }
            return hang(size: size, keepingRightEdge: settlingEdge)
        }
        saved.card.highlight = { [anchor] in anchor.light($0) }
        anchor.highlight = { [weak self] in self?.item.button?.highlight($0) }
        anchor.menuOpens = { [saved, asks] in
            asks.menuOpens()
            saved.menuOpens()
        }
        anchor.menuCloses = { [asks] in asks.menuCloses() }
        asks.settleItem = saved.settleItem
        asks.answers = { [appState] call, answer in
            appState.answer(call, answer)
        }
        // ADR 0017 D56
        asks.stops = { [appState] call in
            Task.immediate { await appState.stopKeeping(call) }
        }
        anchor.itemMoves = { [saved] in saved.card.follow() }
        saved.card.up = { [anchor] in anchor.follows($0) }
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
    private func hang(size: NSSize, keepingRightEdge edge: CGFloat? = nil) -> DropCard.Place? {
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return nil }
        return DropCard.Place.hanging(
            size, under: spot?.settled(keepingRightEdge: edge), in: screen.visibleFrame,
            display: screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? CGDirectDisplayID)
    }

    private var spot: DropCard.ItemSpot? {
        guard item.isVisible, let button = item.button, let window = button.window,
            window.occlusionState.contains(.visible)
        else { return nil }
        return DropCard.ItemSpot(
            button: window.convertToScreen(button.convert(button.bounds, to: nil)),
            window: window.frame)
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
    // ADR 0011 D380
    let resized: () -> Void

    var body: some View {
        let _ = BenchCount.hit("LivePanel")
        MeetingPanelContent(
            appName: recording.appName, appIcon: appIcon, minute: meetings.minute,
            isPaused: meetings.isPaused, excerpt: meetings.excerpt, title: meetings.eventTitle,
            callUnheard: meetings.callUnheard, people: meetings.people, markKeys: markKeys,
            actions: actions
        )
        .onChange(of: meetings.people.isEmpty) { resized() }
    }
}
