import AppKit
import AwaazMeetings
import SwiftUI

// ADR 0011 D387
final class AskCards {
    enum Answer: Equatable {
        case keep
        case notNow
    }

    var answers: (CallWatch.Call, Answer) -> Void = { _, _ in }
    // ADR 0017 D56
    var stops: (CallWatch.Call) -> Void = { _ in }
    var settleItem: () -> Void = {}
    var announce: @MainActor (String) -> Void = SavedCards.post
    var icon: (String) -> NSImage? = { AppIcons.workspace.icon(for: $0) }
    let card: DropCard
    private let watcher: CallWatcher
    private var shown: CallWatch.Call?
    private var waiting: CallWatch.Call?
    private var menuIsOpen = false
    private var noticed: CallWatch.Call?

    init(watcher: CallWatcher, card: DropCard = DropCard()) {
        self.watcher = watcher
        self.card = card
        card.freed = { [weak self] in self?.showWaiting() }
        watcher.kept = { [weak self] in self?.notice($0) }
        follow()
    }

    // ADR 0017 D56
    static func iconApps(for call: CallWatch.Call) -> [String] {
        guard let service = call.service, CallApps.service(ofApp: call.bundleID) != service else {
            return [call.bundleID]
        }
        return CallApps.apps(of: service)
    }

    private func icon(of call: CallWatch.Call) -> NSImage? {
        Self.iconApps(for: call).lazy.compactMap { self.icon($0) }.first
    }

    static func ask(
        for call: CallWatch.Call, event: String? = nil, takesAlways: Bool = true
    ) -> AskCard.Ask {
        AskCard.Ask(
            bundleID: call.bundleID, call: call.service?.inSentence ?? "\(call.appName) call",
            ruleName: call.service?.title ?? call.appName, event: event, takesAlways: takesAlways)
    }

    func menuOpens() {
        menuIsOpen = true
        endNotice()
        if let waiting {
            self.waiting = nil
            return answers(waiting, .notNow)
        }
        guard shown != nil else { return }
        card.dismiss()
    }

    // ADR 0011 D387
    func menuCloses() {
        menuIsOpen = false
        guard waiting != nil else { return }
        Task { [weak self] in self?.showWaiting() }
    }

    private func follow() {
        withObservationTracking {
            sync(watcher.asking)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    private func sync(_ asking: CallWatch.Call?) {
        if asking != waiting { waiting = nil }
        guard asking != shown else { return }
        guard let asking else {
            shown = nil
            return card.dismiss()
        }
        // ADR 0011 D387
        guard shown != nil || !card.isShown, !menuIsOpen else {
            waiting = asking
            return
        }
        show(asking)
    }

    private func show(_ call: CallWatch.Call) {
        settleItem()
        let ask = Self.ask(
            for: call, event: watcher.askingEvent, takesAlways: watcher.takesAlways(call))
        let content = AskCard(
            ask: ask, icon: icon(of: call),
            keep: { [weak self] in self?.answered(call, .keep) },
            notNow: { [weak self] in self?.answered(call, .notNow) })
        shown = call
        card.show(content, for: Brand.Meeting.askHold) { [weak self] in self?.gone(call) }
        guard shown == call else { return }
        announce("\(ask.title) Awaaz asks from the menu bar.")
    }

    func answered(_ call: CallWatch.Call, _ answer: Answer) {
        guard shown == call else { return }
        shown = nil
        answers(call, answer)
        card.dismiss()
    }

    // ADR 0011 D387
    private func showWaiting() {
        guard !menuIsOpen, !card.isShown, let call = waiting, watcher.mayAsk else { return }
        waiting = nil
        guard watcher.asking == call else { return }
        show(call)
    }

    private func gone(_ call: CallWatch.Call) {
        guard shown == call else { return }
        shown = nil
        answers(call, .notNow)
    }

    // ADR 0017 D56
    private func notice(_ kept: CallWatcher.Kept) {
        guard shown == nil else { return }
        settleItem()
        let call = kept.call
        let title = KeepingNotice.title(
            call: Self.ask(for: call).call, event: kept.event)
        let content = KeepingNotice(title: title, icon: icon(of: call)) {
            [weak self] in
            guard let self, noticed == call else { return }
            endNotice()
            stops(call)
        }
        noticed = call
        card.show(content, for: Brand.Meeting.noticeHold) { [weak self] in
            if self?.noticed == call { self?.noticed = nil }
        }
        guard noticed == call else { return }
        announce("\(title). \(AskCard.promise)")
    }

    // ADR 0017 D56
    func endNotice() {
        guard noticed != nil else { return }
        noticed = nil
        card.dismiss()
    }
}
