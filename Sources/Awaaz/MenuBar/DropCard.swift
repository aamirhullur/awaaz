import AppKit
import SwiftUI

// ADR 0011 D385
protocol CardWindow: AnyObject {
    var pointer: (Bool) -> Void { get set }
    var size: NSSize { get }
    var hasPointer: Bool { get }
    func hang(at rest: NSRect)
    func move(to rest: NSRect)
    func lift(then done: @escaping @MainActor () -> Void)
    func vanish()
}

// ADR 0011 D385
final class DropCard {
    struct Place: Equatable {
        let rest: NSRect
        let underItem: Bool
        var display: CGDirectDisplayID?

        // ADR 0011 D380
        static func hanging(
            _ size: NSSize, under item: NSRect?, in visible: NSRect,
            display: CGDirectDisplayID? = nil
        ) -> Place {
            let margin = Brand.Meeting.screenMargin
            let center = item?.midX ?? visible.maxX - margin - size.width / 2
            let x = min(
                max(center - size.width / 2, visible.minX + margin),
                visible.maxX - size.width - margin)
            let top = min(item?.minY ?? visible.maxY, visible.maxY)
            return Place(
                rest: NSRect(
                    x: x.rounded(), y: (top - Brand.Meeting.hangGap - size.height).rounded(),
                    width: size.width, height: size.height),
                underItem: item != nil, display: display)
        }
    }

    // ADR 0011 D386
    struct ItemSpot: Equatable {
        let button: NSRect
        let window: NSRect

        func settled(keepingRightEdge edge: CGFloat?) -> NSRect {
            guard let edge else { return button }
            return button.offsetBy(dx: edge - window.maxX, dy: 0)
        }
    }

    var place: (NSSize) -> Place? = { _ in nil }
    var highlight: (Bool) -> Void = { _ in }
    var up: (Bool) -> Void = { _ in }
    var freed: () -> Void = {}
    private var window: (any CardWindow)?
    private var leaving: (any CardWindow)?
    private var highlighted = false
    private var gone: () -> Void = {}
    private var display: CGDirectDisplayID?
    private let hold: CardHold
    private let make: @MainActor (AnyView) -> any CardWindow

    init(
        clock: some Clock<Duration> = ContinuousClock(),
        make: @escaping @MainActor (AnyView) -> any CardWindow = DropCard.panel
    ) {
        hold = CardHold(clock: clock)
        self.make = make
        hold.ends = { [weak self] in self?.dismiss() }
    }

    var isShown: Bool { window != nil }

    // ADR 0011 D387
    func show(_ content: some View, for duration: Duration, gone: @escaping () -> Void = {}) {
        goes()
        leaving?.vanish()
        leaving = nil
        window?.vanish()
        window = nil
        let window = make(AnyView(content.meetingSurface(radius: Brand.Meeting.radius)))
        guard let place = place(window.size) else {
            lit(false)
            up(false)
            return gone()
        }
        self.gone = gone
        window.pointer = { [hold] in hold.isPointerOn = $0 }
        self.window = window
        display = place.display
        hold.isPointerOn = false
        hold.start(duration)
        window.hang(at: place.rest)
        lit(place.underItem)
        up(true)
    }

    func follow() {
        guard let window, let place = place(window.size) else { return }
        guard place.display == display else { return dismiss() }
        window.move(to: place.rest)
        hold.isPointerOn = window.hasPointer
        lit(place.underItem)
    }

    func dismiss() {
        guard let window else { return }
        goes()
        hold.cancel()
        self.window = nil
        leaving = window
        lit(false)
        up(false)
        freed()
        window.lift { [weak self, weak window] in
            if let self, leaving === window { leaving = nil }
        }
    }

    func vanish() {
        goes()
        hold.cancel()
        leaving?.vanish()
        leaving = nil
        window?.vanish()
        window = nil
        lit(false)
        up(false)
        freed()
    }

    private func goes() {
        let gone = gone
        self.gone = {}
        gone()
    }

    private func lit(_ on: Bool) {
        guard on != highlighted else { return }
        highlighted = on
        highlight(on)
    }

    static func panel(_ content: AnyView) -> any CardWindow {
        let window = MeetingWindow(reach: .clicks)
        let host = Host(rootView: content)
        // ADR 0011 D380
        host.sizingOptions = [.intrinsicContentSize]
        window.contentView = host
        return window
    }

    // ADR 0011 D385
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

extension MeetingWindow: CardWindow {
    var size: NSSize { contentView?.fittingSize ?? .zero }
    var hasPointer: Bool { rest.contains(NSEvent.mouseLocation) }

    func hang(at rest: NSRect) {
        self.rest = rest
        drop()
        orderFrontRegardless()
        trackPointer()
    }

    func move(to rest: NSRect) { self.rest = rest }
}
