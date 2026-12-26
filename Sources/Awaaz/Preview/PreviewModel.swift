import AppKit
import Observation
import SwiftUI

// ADR 0011 D235
@Observable
final class PreviewModel {
    private(set) var text = PreviewText()
    private(set) var levels = LevelHistory()
    var deviceName = ""
    var isLocked = false
    var lockHint = ""
    var isRawMode = false
    var phase: PreviewPhase = .idle {
        didSet {
            if phase != oldValue { BenchControl.note("phase \(phase)") }
            phaseChanged(from: oldValue)
        }
    }
    // ADR 0011 D236
    private(set) var shownPhase: PreviewPhase = .armed
    var autoHides = true
    var cardWidth = Brand.Panel.cardWidth
    var contentSize = CGSize.zero
    var isPresented = false
    // ADR 0011 D237
    var dispatch = DispatchFrame.still
    var textHeight: CGFloat = 0
    // ADR 0011 D238
    var dispatchTarget: CGPoint?
    // ADR 0013 D73
    var carryStartedAt: Date?

    private(set) var isShown = false
    private(set) var isCard = false
    private(set) var leavesByDispatch = false
    @ObservationIgnored var noticeAction: (() -> Void)?
    // ADR 0011 D239
    @ObservationIgnored var noticeActionFrame = CGRect.null
    @ObservationIgnored var carryDone: (() -> Void)?
    @ObservationIgnored var wentIdle: () -> Void = {}
    // ADR 0011 D240
    var carryDoneFrame = CGRect.null
    // ADR 0011 D241
    var standsAside = false
    // ADR 0011 D356
    @ObservationIgnored var isPointerOnCard = false {
        didSet {
            guard isPointerOnCard != oldValue else { return }
            if isPointerOnCard { pauseNoticeHold() } else { runNoticeHold() }
        }
    }
    // ADR 0011 D242
    @ObservationIgnored var announce: @MainActor (String) -> Void = {
        PreviewModel.postAnnouncement($0)
    }
    @ObservationIgnored private var delayedShow: Task<Void, Never>?
    @ObservationIgnored private var hold: Task<Void, Never>?
    @ObservationIgnored private var noticeLeft: Duration?
    @ObservationIgnored private var noticeElapsed: (() -> Duration)?
    // ADR 0013 D74
    @ObservationIgnored var wordClock: () -> Date = { .now }
    // ADR 0011 D392
    @ObservationIgnored var reduceMotion: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let stopwatch: () -> () -> Duration

    init(clock: some Clock<Duration> = ContinuousClock()) {
        self.clock = clock
        stopwatch = {
            let start = clock.now
            return { start.duration(to: clock.now) }
        }
    }

    var caption: String {
        shownPhase.caption(rawMode: isRawMode)
    }

    var showsLockBadge: Bool {
        isLocked && (shownPhase == .armed || shownPhase == .listening)
    }

    var hint: String {
        guard shownPhase == .listening else { return "" }
        return isLocked ? lockHint : deviceName
    }

    func setTranscript(committed: String, volatile: String) {
        let motion = Self.motion
        text.show(
            committed: committed, volatile: volatile, at: wordClock(), firm: motion.firm,
            arrive: motion.arrive)
        textChanged()
    }

    func write(_ written: String, isFinal: Bool) {
        let motion = Self.motion
        text.write(written, isFinal: isFinal, at: wordClock(), out: motion.out, in: motion.in)
        textChanged()
    }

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

    // ADR 0011 D244
    func tapNotice(at point: CGPoint) -> Bool {
        guard phase.notice?.action != nil, noticeActionFrame.contains(point),
            let noticeAction
        else { return false }
        noticeAction()
        return true
    }

    func tapCarryDone(at point: CGPoint) -> Bool {
        guard shownPhase.isCarrying, phase.isCarrying, carryDoneFrame.contains(point),
            let carryDone
        else { return false }
        carryDone()
        return true
    }

    // ADR 0011 D245
    nonisolated static func standsAside(pointer: CGPoint, card: CGRect, done: CGRect) -> Bool {
        card.contains(pointer) && !done.contains(pointer)
    }

    // ADR 0011 D246
    func push(_ heights: [Double]) {
        levels.push(heights, at: .now)
    }

    func showLevels(_ heights: [Double]) {
        levels = LevelHistory(settled: heights)
    }

    func dispatchFinished() {
        leavesByDispatch = false
        dispatch = .still
    }

    private func textChanged() {
        guard !text.isEmpty, phase != .idle else { return }
        isCard = true
        show()
    }

    private func phaseChanged(from previous: PreviewPhase) {
        // ADR 0011 D247
        guard phase != previous || phase.hold != nil else { return }
        hold?.cancel()
        hold = nil
        noticeLeft = nil
        noticeElapsed = nil
        if phase != .idle {
            shownPhase = phase
        }
        // ADR 0011 D248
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
                text.firmAll(at: wordClock(), firm: Self.motion.firm)
            }
            // ADR 0011 D249
            guard isShown || !text.isEmpty else {
                delayedShow?.cancel()
                delayedShow = nil
                break
            }
            show()
        case .notice(let notice):
            show()
            if autoHides {
                noticeLeft = notice.hold
                runNoticeHold()
            }
        case .inserted, .landed, .carrying, .carryMissed, .leftOnClipboard, .clipboardFallback,
            .nothingHeard, .undone, .copied, .error:
            if isShown || phase != .nothingHeard {
                show()
            }
            let dispatches = phase.dispatches && dispatchTarget != nil
            if autoHides, let duration = phase.hold(dispatching: dispatches && !reduceMotion()) {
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
        // ADR 0011 D389
        if phase == .idle { wentIdle() }
    }

    private func runNoticeHold() {
        guard let left = noticeLeft, noticeElapsed == nil, !isPointerOnCard else { return }
        noticeElapsed = stopwatch()
        hold = Task {
            try? await clock.sleep(for: left)
            guard !Task.isCancelled else { return }
            phase = .idle
        }
    }

    private func pauseNoticeHold() {
        guard let left = noticeLeft, let noticeElapsed else { return }
        hold?.cancel()
        hold = nil
        self.noticeElapsed = nil
        noticeLeft = max(.zero, left - noticeElapsed())
    }

    // ADR 0011 D250
    private func scheduleShow() {
        guard !isShown, delayedShow == nil else { return }
        delayedShow = Task {
            try? await clock.sleep(for: Brand.Timing.armedShowDelay)
            guard !Task.isCancelled else { return }
            show()
        }
    }

    private func show() {
        delayedShow?.cancel()
        delayedShow = nil
        guard !isShown else { return }
        isShown = true
    }

    // ADR 0011 D251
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
