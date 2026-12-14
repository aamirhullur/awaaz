import AppKit
import SwiftUI

// ADR 0011 D386
final class SavedCards {
    var settleItem: () -> Void = {}
    var open: (UUID) -> Void = { _ in }
    var announce: @MainActor (String) -> Void = SavedCards.post
    let card: DropCard
    private let meetings: MeetingCoordinator
    private var showing = false

    init(meetings: MeetingCoordinator, card: DropCard = DropCard()) {
        self.meetings = meetings
        self.card = card
        meetings.saved = { [weak self] in self?.show($0) }
        follow()
    }

    func menuOpens() {
        card.dismiss()
    }

    private func show(_ saved: SavedMeeting) {
        guard meetings.phase == .idle else { return }
        settleItem()
        let content = SavedCard(saved: saved) { [weak self] in
            self?.card.dismiss()
            self?.open(saved.id)
        }
        showing = true
        card.show(content, for: Brand.Meeting.savedHold) { [weak self] in self?.showing = false }
        announce(saved.announcement)
    }

    private func follow() {
        withObservationTracking {
            // ADR 0017 D56
            if meetings.phase != .idle, showing { card.dismiss() }
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    // ADR 0011 D251
    static func post(_ text: String) {
        NSAccessibility.post(
            element: NSApplication.shared, notification: .announcementRequested,
            userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }
}
