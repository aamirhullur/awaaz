import AppKit
import Observation
import SwiftUI

/// State the preview panel renders. The coordinator writes it, `PreviewView` reads it and
/// `PreviewPanel` shows, hides and dispatches the window from it.
@Observable
final class PreviewModel {
    /// The words on screen and their animation starts.
    private(set) var text = PreviewText()
    /// The trace: this take's level buckets.
    private(set) var levels = LevelHistory()
    /// The microphone in use, shown as the hint while listening.
    var deviceName = ""
    /// Whether the take records hands-free, started by a double tap.
    var isLocked = false
    /// How to stop a locked take, shown as its hint in place of the microphone.
    var lockHint = ""
    /// Raw mode captions say Inserting where dictation says Writing.
    var isRawMode = false
    /// The stage of the take. Setting it drives the panel, the holds and the announcements.
    var phase: PreviewPhase = .idle {
        didSet { phaseChanged(from: oldValue) }
    }
    /// What the panel draws: the last phase that was not idle, so a leaving panel keeps its
    /// caption and indicator instead of blanking them on the way out.
    private(set) var shownPhase: PreviewPhase = .armed
    /// Whether terminal states hide the panel after their hold. The launch demos turn it off.
    var autoHides = true
    /// Card width; the panel narrows it on small screens.
    var cardWidth = Brand.Panel.cardWidth
    /// The card's size as SwiftUI laid it out; the panel dispatches from its centre.
    var contentSize = CGSize.zero
    /// The animated on-screen state the panel drives; the view fades, scales and blurs on it.
    var isPresented = false
    /// How far the dispatch has gone, 0 to 1; the view scales toward the target on it.
    var dispatchProgress: Double = 0
    /// The card's opacity while it is dispatched, fading to nothing over the dispatch time.
    var dispatchOpacity: Double = 1
    /// The text block's height as laid out; the card's height follows it with panelGrow.
    var textHeight: CGFloat = 0
    /// Where the text went, in AppKit screen coordinates, when the focused field reported it.
    var dispatchTarget: CGPoint?
    /// When the take on the card started being carried, for the bar that runs down under it;
    /// a snapshot sets it ahead of now to hold the bar full.
    var carryStartedAt: Date?

    /// Whether the panel should be on screen: after the armed delay, or at once with text.
    private(set) var isShown = false
    /// Once the first word arrives the pill is a card until the next take.
    private(set) var isCard = false
    /// Set when the inserted hold ends with a target, so the panel leaves by dispatch.
    private(set) var leavesByDispatch = false
    /// What the notice's button does; `FixLearning` sets it with each notice.
    @ObservationIgnored var noticeAction: (() -> Void)?
    /// Where the notice's button is, in the panel's content coordinates with the origin at the
    /// top left; the view reports it so the panel can take a click on it before the drag does.
    @ObservationIgnored var noticeActionFrame = CGRect.null
    /// What the carried take's Done does: ends the carry with the words kept on the clipboard.
    @ObservationIgnored var carryDone: (() -> Void)?
    /// Where Done is, in the panel's content coordinates with the origin at the top left, as for
    /// the notice's button. Observed: the panel works out again whether the card stands aside
    /// when Done moves under a pointer that did not.
    var carryDoneFrame = CGRect.null
    /// Whether the card stands aside for the box under it: a take is carried and the pointer is
    /// on the card but not on Done, so the card fades and lets clicks through.
    var standsAside = false
    /// Whether the pointer is on the card now; the panel answers it. A notice's hold waits while
    /// it is.
    @ObservationIgnored var isPointerOnCard: () -> Bool = { false }
    /// Says a state change to VoiceOver; the panel never takes focus. Tests listen in.
    @ObservationIgnored var announce: @MainActor (String) -> Void = {
        PreviewModel.postAnnouncement($0)
    }
    @ObservationIgnored private var delayedShow: Task<Void, Never>?
    @ObservationIgnored private var hold: Task<Void, Never>?
    /// What the holds and the armed delay sleep on: real time in the app, a clock a test moves
    /// by hand in the coordinator's tests.
    @ObservationIgnored private let clock: any Clock<Duration>

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    /// The caption row text for what is shown.
    var caption: String {
        shownPhase.caption(rawMode: isRawMode)
    }

    /// Whether the lock badge is on the panel: while a locked take is armed or listening.
    var showsLockBadge: Bool {
        isLocked && (shownPhase == .armed || shownPhase == .listening)
    }

    /// The microphone name while listening, or how to stop a locked take; empty in every other
    /// state. The card shows it once it has grown; the pill never does.
    var hint: String {
        guard shownPhase == .listening else { return "" }
        return isLocked ? lockHint : deviceName
    }

    /// Shows the recogniser's text: committed words in textPrimary, the volatile tail after them.
    func setTranscript(committed: String, volatile: String) {
        let motion = Self.motion
        text.show(
            committed: committed, volatile: volatile, at: .now, firm: motion.firm,
            arrive: motion.arrive)
        textChanged()
    }

    /// Shows the writer's text so far; `isFinal` once it is the whole text.
    func write(_ written: String, isFinal: Bool) {
        let motion = Self.motion
        text.write(written, isFinal: isFinal, at: .now, out: motion.out, in: motion.in)
        textChanged()
    }

    /// Replaces the text through the settle: the shaped transcript after a writer timeout.
    func replaceText(with replacement: String) {
        let motion = Self.motion
        text.replace(with: replacement, at: .now, out: motion.out, in: motion.in)
        textChanged()
    }

    /// Shows an outcome that belongs to no take, the undo's, as a pill of its own: whatever the
    /// last take left on the card is cleared first.
    func showAlone(_ outcome: PreviewPhase) {
        isCard = false
        text.reset()
        textHeight = 0
        levels.reset()
        dispatchTarget = nil
        leavesByDispatch = false
        autoHides = true
        phase = outcome
    }

    /// Runs the notice's button when `point`, in the panel's content coordinates, is on it and
    /// a notice with a button is up; returns whether it did, so the panel drags otherwise.
    func tapNotice(at point: CGPoint) -> Bool {
        guard phase.notice?.action != nil, noticeActionFrame.contains(point),
            let noticeAction
        else { return false }
        noticeAction()
        return true
    }

    /// Runs Done when `point`, in the panel's content coordinates, is on it while a take is
    /// carried; returns whether it did, so the panel drags otherwise.
    func tapCarryDone(at point: CGPoint) -> Bool {
        guard shownPhase.isCarrying, phase.isCarrying, carryDoneFrame.contains(point),
            let carryDone
        else { return false }
        carryDone()
        return true
    }

    /// Whether the card stands aside with the pointer at `pointer`: on the card, off Done. All
    /// in one coordinate space.
    nonisolated static func standsAside(pointer: CGPoint, card: CGRect, done: CGRect) -> Bool {
        card.contains(pointer) && !done.contains(pointer)
    }

    /// The tick a notice's hold counts down in, skipping the ticks the pointer is on the card.
    static let noticeTick: Duration = .milliseconds(100)

    /// Adds level buckets as trace heights, 0 to 1 of the slot.
    func push(_ heights: [Double]) {
        levels.push(heights, at: .now)
    }

    /// Shows a trace already scrolled in, for the static preview demos.
    func showLevels(_ heights: [Double]) {
        levels = LevelHistory(settled: heights)
    }

    /// The panel calls this when the dispatch has run its course.
    func dispatchFinished() {
        leavesByDispatch = false
        dispatchProgress = 0
        dispatchOpacity = 1
    }

    private func textChanged() {
        guard !text.isEmpty, phase != .idle else { return }
        isCard = true
        show()
    }

    private func phaseChanged(from previous: PreviewPhase) {
        // A held outcome set again, a second Copied, starts its hold over and is said again.
        guard phase != previous || phase.hold != nil else { return }
        hold?.cancel()
        hold = nil
        if phase != .idle {
            shownPhase = phase
        }
        // The bar starts full when the carry starts, and again after a miss, since the
        // carrier's clock starts again then too.
        if phase == .carryMissed || (phase == .carrying && previous != .carryMissed) {
            carryStartedAt = .now
        }
        if !phase.isCarrying {
            standsAside = false
        }
        if phase.notice?.action == nil {
            noticeAction = nil
            noticeActionFrame = .null
        }
        switch phase {
        case .idle:
            delayedShow?.cancel()
            delayedShow = nil
            isShown = false
        case .armed:
            isCard = false
            text.reset()
            textHeight = 0
            levels.reset()
            dispatchTarget = nil
            leavesByDispatch = false
            scheduleShow()
        case .listening:
            if text.isEmpty {
                scheduleShow()
            } else {
                show()
            }
        case .finalizing, .writing:
            if previous == .armed || previous == .listening {
                levels.release(at: .now)
                text.firmAll(at: .now, firm: Self.motion.firm)
            }
            // A release before the pill appeared was an accidental tap: it stays hidden.
            guard isShown || !text.isEmpty else {
                delayedShow?.cancel()
                delayedShow = nil
                break
            }
            show()
        case .notice(let notice):
            show()
            if autoHides {
                hold = Task {
                    var left = notice.hold
                    while left > .zero {
                        try? await clock.sleep(for: Self.noticeTick)
                        guard !Task.isCancelled else { return }
                        if !isPointerOnCard() { left -= Self.noticeTick }
                    }
                    phase = .idle
                }
            }
        case .inserted, .landed, .carrying, .carryMissed, .leftOnClipboard, .clipboardFallback,
            .writerTimedOut, .nothingHeard, .undone, .copied, .error:
            if isShown || phase != .nothingHeard {
                show()
            }
            if autoHides, let duration = phase.hold {
                let dispatches = phase.dispatches && dispatchTarget != nil
                // A miss says so for a moment, then the carry's own caption is back.
                let next: PreviewPhase = phase == .carryMissed ? .carrying : .idle
                hold = Task {
                    try? await clock.sleep(for: duration)
                    guard !Task.isCancelled else { return }
                    leavesByDispatch = dispatches
                    phase = next
                }
            }
        }
        if let announcement = phase.announcement {
            announce(announcement)
        }
    }

    /// Shows the panel after the armed delay, so an accidental tap never shows it.
    private func scheduleShow() {
        guard !isShown, delayedShow == nil else { return }
        delayedShow = Task {
            try? await clock.sleep(for: Brand.Timing.armedShowDelay)
            guard !Task.isCancelled else { return }
            show()
        }
    }

    /// Puts the panel on screen.
    private func show() {
        delayedShow?.cancel()
        delayedShow = nil
        guard !isShown else { return }
        isShown = true
    }

    /// The panel never takes focus, so VoiceOver hears state changes as announcements.
    private static func postAnnouncement(_ text: String) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    /// The word motions in force: staggered, or plain crossfades under reduced motion.
    private static var motion:
        (
            firm: Brand.Motion.WordMotion, arrive: Brand.Motion.WordMotion,
            out: Brand.Motion.WordMotion, in: Brand.Motion.WordMotion
        )
    {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return (
                Brand.Motion.Reduced.textFirm, Brand.Motion.Reduced.textArrive,
                Brand.Motion.Reduced.textSettleOut, Brand.Motion.Reduced.textSettleIn
            )
        }
        return (
            Brand.Motion.textFirm, Brand.Motion.textArrive, Brand.Motion.textSettleOut,
            Brand.Motion.textSettleIn
        )
    }
}
