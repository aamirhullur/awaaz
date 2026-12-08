import AppKit
import AwaazMeetings
import SwiftUI

// ADR 0011 D387
final class AskCards {
    enum Answer: Equatable {
        case keep(always: Bool)
        case notNow
    }

    var answers: (CallWatch.Call, Answer) -> Void = { _, _ in }
    var settleItem: () -> Void = {}
    var announce: @MainActor (String) -> Void = SavedCards.post
    var icon: (String) -> NSImage? = { AppIconLookup.icon(for: $0) }
    let card: DropCard
    private let watcher: CallWatcher
    private var shown: CallWatch.Call?

    init(watcher: CallWatcher, card: DropCard = DropCard()) {
        self.watcher = watcher
        self.card = card
        follow()
    }

    static func ask(for call: CallWatch.Call) -> AskCard.Ask {
        AskCard.Ask(
            bundleID: call.bundleID, call: call.service?.inSentence ?? "\(call.appName) call",
            ruleName: call.service?.title ?? call.appName)
    }

    func menuOpens() {
        guard shown != nil else { return }
        card.dismiss()
    }

    private func follow() {
        withObservationTracking {
            sync(watcher.asking)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    private func sync(_ asking: CallWatch.Call?) {
        guard asking != shown else { return }
        guard let asking else {
            shown = nil
            return card.dismiss()
        }
        show(asking)
    }

    private func show(_ call: CallWatch.Call) {
        settleItem()
        let ask = Self.ask(for: call)
        let content = AskCard(
            ask: ask, icon: icon(call.bundleID),
            keep: { [weak self] in self?.answered(call, .keep(always: $0)) },
            notNow: { [weak self] in self?.answered(call, .notNow) })
        shown = call
        card.show(content, for: Brand.Meeting.askHold) { [weak self] in self?.gone(call) }
        guard shown == call else { return }
        announce("Keep this \(ask.call) as text? Awaaz asks from the menu bar.")
    }

    func answered(_ call: CallWatch.Call, _ answer: Answer) {
        guard shown == call else { return }
        shown = nil
        answers(call, answer)
        card.dismiss()
    }

    private func gone(_ call: CallWatch.Call) {
        guard shown == call else { return }
        shown = nil
        answers(call, .notNow)
    }
}
