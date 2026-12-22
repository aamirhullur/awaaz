import AppKit
import SwiftUI

// ADR 0011 D403
struct LineWindow: View {
    let line: LineModel
    @Environment(AppState.self) private var appState
    @FocusState private var isAskFocused: Bool
    @FocusState private var isPageFocused: Bool
    @State private var isPinched = false
    // ADR 0011 D404
    @State private var isNarrow = false

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = AppClock.now(or: timeline.date)
            content(now: now)
                // ADR 0011 D416
                .onChange(of: AppClock.calendar.startOfDay(for: now)) { line.dayChanged() }
        }
        .flavorTitle(title)
        .toolbar {
            // ADR 0011 D404
            ToolbarItem(placement: .navigation) { LineCrumbs(line: line, isNarrow: isNarrow) }
                .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible)
            ToolbarItem(placement: .primaryAction) { LineTools(line: line, find: ask) }
                .sharedBackgroundVisibility(.hidden)
        }
        // ADR 0011 D404
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width < Brand.Line.wideLeast
        } action: { isNow in
            isNarrow = isNow
        }
        // ADR 0011 D417
        .onAppear { Task { focus() } }
        .onExitCommand { line.zoomOut() }
        .simultaneousGesture(pinch)
        // ADR 0011 D417
        .onChange(of: line.pageID) { focus() }
        .onChange(of: line.lit) { _, lit in if lit == nil { isAskFocused = true } }
        // ADR 0011 D410
        .onChange(of: appState.coordinator.activity) { _, activity in
            if activity == .listening { listen() }
        }
        .modifier(LineFollowing(line: line))
    }

    private func content(now: Date) -> some View {
        VStack(spacing: 0) {
            LineStrip(line: line, scene: line.scene(at: now))
                .zIndex(1)
            Divider()
                .opacity(line.place.isOnTheLine ? 1 : 0)
            ZStack {
                page(now: now)
                    .padding(.top, line.place.isOnTheLine ? 0 : Brand.Spacing.md)
                    .id(line.pageID)
                    .transition(Brand.Motion.pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // ADR 0011 D417
            .focusable(!line.place.isOnTheLine, interactions: .edit)
            .focusEffectDisabled()
            .focused($isPageFocused)
            .scrollContentBackground(.hidden)
            .background(Brand.Color.page)
            .clipped()
            .overlay(alignment: .bottom) { if line.place.isOnTheLine { asking } }
            .animation(Brand.Motion.stateSwap, value: line.pageID)
        }
    }

    @ViewBuilder private func page(now: Date) -> some View {
        if line.isAsking {
            LineFoundPage(line: line)
        } else {
            switch line.place {
            case .week: LineWeekPage(line: line)
            case .day: LineDayPage(line: line, now: now)
            case .call: LineCallPage(line: line)
            case .words: DictionaryPage()
            case .privacy: PrivacyPage()
            case .settings: SettingsPage()
            }
        }
    }

    private var asking: some View {
        VStack(spacing: Brand.Spacing.sm) {
            if let trouble { LineTrouble(text: trouble) }
            asker
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            LinearGradient(
                stops: [
                    .init(color: Brand.Color.page.opacity(0), location: 0),
                    .init(color: Brand.Color.page, location: Brand.Line.askCover),
                ], startPoint: .top, endPoint: .bottom
            )
            .frame(height: Brand.Line.askFade)
            .allowsHitTesting(false)
        }
    }

    // ADR 0011 D418
    private var trouble: String? {
        line.error ?? appState.storeError ?? appState.history.error ?? appState.transcripts.error
    }

    private var asker: some View {
        LineAsk(line: line, isFocused: $isAskFocused)
            // ADR 0011 D404
            .onKeyPress(.leftArrow) { turn(by: -1) }
            .onKeyPress(.rightArrow) { turn(by: 1) }
            // ADR 0011 D417
            .onKeyPress(.upArrow) { line.step(by: -1) ? .handled : .ignored }
            .onKeyPress(.downArrow) { line.step(by: 1) ? .handled : .ignored }
            .onKeyPress(.space) { line.playLit() ? .handled : .ignored }
            .onSubmit { line.openLit() }
            .padding(.horizontal, Brand.Line.margin)
            .padding(.bottom, Brand.Line.askBottom)
    }

    private var title: String {
        switch line.place {
        case .week, .day: Page.today.title
        case .call: line.focused?.title ?? Page.meetings.title
        case .words, .privacy, .settings: line.place.page.title
        }
    }

    // ADR 0011 D417
    private func focus() {
        if line.place.isOnTheLine { isAskFocused = true } else { isPageFocused = true }
    }

    private func ask() {
        if !line.place.isOnTheLine { line.go(to: .day) }
        isAskFocused = true
    }

    // ADR 0011 D410
    private func listen() {
        guard line.place.isOnTheLine, NSApp.isActive, let window = NSApp.keyWindow,
            window === NSApp.mainWindow
        else { return }
        if isAskFocused, !line.query.isEmpty {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        } else if !(window.firstResponder is NSText) {
            isAskFocused = true
        }
    }

    private func turn(by days: Int) -> KeyPress.Result {
        guard line.query.isEmpty, line.place == .day || line.place == .week else {
            return .ignored
        }
        line.turn(by: days)
        return .handled
    }

    // ADR 0011 D404
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard !isPinched, line.place.isOnTheLine else { return }
                if value.magnification > Brand.Line.zoomIn {
                    isPinched = true
                    zoomIn()
                } else if value.magnification < Brand.Line.zoomOut {
                    isPinched = true
                    line.lit = nil
                    line.zoomOut()
                }
            }
            .onEnded { _ in isPinched = false }
    }

    private func zoomIn() {
        if let spot = line.hovered { return line.open(spot) }
        if line.place == .week { line.go(to: .day) }
    }
}

// ADR 0011 D418
private struct LineTrouble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Brand.Font.historyMeta)
            .foregroundStyle(Brand.Color.danger)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Brand.Spacing.md)
            .padding(.vertical, Brand.Spacing.xs)
            .background(
                Brand.Color.page,
                in: .rect(cornerRadius: Brand.Line.crumbRadius, style: .continuous)
            )
            .padding(.horizontal, Brand.Line.margin)
            .accessibilityIdentifier("line.trouble")
    }
}

// ADR 0011 D411
private struct LineFollowing: ViewModifier {
    let line: LineModel
    @Environment(AppState.self) private var appState

    private struct Events: Equatable {
        let week: Date
        let access: CalendarAccess
    }

    func body(content: Content) -> some View {
        let history = appState.history
        let meetings = appState.transcripts
        content
            .onAppear { line.follow(history, meetings) }
            .onChange(of: history.revision) { line.reloadTalks() }
            // ADR 0011 D415
            .onChange(of: meetings.revision) { line.reloadCalls() }
            .onChange(of: meetings.conversation) { _, conversation in
                if let conversation { line.take(conversation) }
            }
            .onChange(of: appState.page, initial: true) { _, page in
                line.follow(page, takes: history.selected)
                appState.page = line.place.page
            }
            .onChange(of: meetings.openID, initial: true) { _, id in line.follow(call: id) }
            .onChange(of: line.place) { _, place in
                appState.page = place.page
                if case .call(let id) = place {
                    if meetings.openID != id { meetings.open(id) }
                } else if meetings.openID != nil {
                    meetings.close()
                }
            }
            .onChange(of: line.lit) { _, lit in
                guard case .talk(let id) = lit else { return history.selection = [] }
                history.select(id, scroll: false)
            }
            .task { await meetings.follow(appState.meetings) }
            // ADR 0011 D408
            .task(id: Events(week: line.week.start, access: appState.calendarAccess)) {
                await line.readEvents(from: appState.meetings)
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification)
            ) { _ in
                Task { await line.readEvents(from: appState.meetings) }
            }
    }
}
