import AppKit
import SwiftUI

// ADR 0011 D383
final class DropCard {
    var place: (MeetingWindow, NSSize) -> Void = { _, _ in }
    var shownChanged: (Bool) -> Void = { _ in }
    private var window: MeetingWindow?
    private var leaving: MeetingWindow?
    private let hold: CardHold

    init(clock: some Clock<Duration> = ContinuousClock()) {
        hold = CardHold(clock: clock)
        hold.ends = { [weak self] in self?.dismiss() }
    }

    var isShown: Bool { window != nil }

    func show(_ content: some View, for duration: Duration) {
        leaving?.vanish()
        leaving = nil
        window?.vanish()
        let window = MeetingWindow(reach: .clicks)
        let host = Host(rootView: AnyView(content.meetingSurface(radius: Brand.Meeting.radius)))
        // ADR 0011 D380
        host.sizingOptions = [.intrinsicContentSize]
        window.contentView = host
        window.pointer = { [hold] in hold.isPointerOn = $0 }
        self.window = window
        place(window, host.fittingSize)
        window.drop()
        window.orderFrontRegardless()
        hold.isPointerOn = false
        hold.start(duration)
        window.trackPointer()
        shownChanged(true)
    }

    func dismiss() {
        guard let window else { return }
        hold.cancel()
        self.window = nil
        leaving = window
        shownChanged(false)
        window.lift { [weak self, weak window] in
            if let self, leaving === window { leaving = nil }
        }
    }

    func vanish() {
        hold.cancel()
        leaving?.vanish()
        leaving = nil
        guard let window else { return }
        self.window = nil
        window.vanish()
        shownChanged(false)
    }

    // ADR 0011 D383
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
