import AppKit
import SwiftUI

/// The Fix bar as AppKit places it: a view the size of the bar and its shadows that answers
/// clicks only on the pill and never takes the focus, so the text view keeps its selection
/// active and the popover opens from it as it does from Return. Pressing it calls `onPress`.
final class FixBarHost: NSView {
    let model = FixBarModel()
    var onPress: (() -> Void)?
    /// Up, or on its way up: it takes clicks. The model's `isShown` follows a moment later the
    /// first time.
    private(set) var isShown = false
    private let hosting: NSHostingView<FixBarView>

    init() {
        hosting = NSHostingView(rootView: FixBarView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.setAccessibilityElement(false)
        super.init(frame: .zero)
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Fix")
        setAccessibilityHidden(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FixBarHost is made in code")
    }

    override var isFlipped: Bool {
        true
    }

    /// The pill and its arrow, shadows not included.
    var barSize: CGSize {
        let margin = Brand.FixBar.shadowMargin
        let fitting = hosting.intrinsicContentSize
        return CGSize(width: fitting.width - margin * 2, height: fitting.height - margin * 2)
    }

    /// Where the pill is in this view.
    private var barRect: NSRect {
        bounds.insetBy(dx: Brand.FixBar.shadowMargin, dy: Brand.FixBar.shadowMargin)
    }

    /// Moves the bar to `bar`, the pill and arrow's frame in the superview, and fades it in.
    /// The first time it is drawn hidden once before it fades in, so the fade plays.
    func show(_ placement: FixBarPlacement, at bar: NSRect) {
        let margin = Brand.FixBar.shadowMargin
        let wasDrawn = !frame.isEmpty
        model.isPressed = false
        model.edge = placement.edge
        model.arrowX = placement.arrowX
        frame = bar.insetBy(dx: -margin, dy: -margin)
        isShown = true
        setAccessibilityHidden(false)
        window?.invalidateCursorRects(for: self)
        guard wasDrawn else {
            hosting.layoutSubtreeIfNeeded()
            Task { [weak self] in
                guard let self, self.isShown else { return }
                self.model.isShown = true
            }
            return
        }
        model.isShown = true
    }

    /// Fades the bar out; it takes no clicks from now on.
    func hide() {
        isShown = false
        model.isShown = false
        model.isPressed = false
        setAccessibilityHidden(true)
        window?.invalidateCursorRects(for: self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isShown, let superview else { return nil }
        return barRect.contains(convert(point, from: superview)) ? self : nil
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        model.isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        model.isPressed = contains(event)
    }

    override func mouseUp(with event: NSEvent) {
        let pressed = model.isPressed && contains(event)
        model.isPressed = false
        if pressed {
            onPress?()
        }
    }

    override func resetCursorRects() {
        if isShown {
            addCursorRect(barRect, cursor: .arrow)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isShown else { return false }
        onPress?()
        return true
    }

    private func contains(_ event: NSEvent) -> Bool {
        barRect.contains(convert(event.locationInWindow, from: nil))
    }
}
