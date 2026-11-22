import AppKit
import SwiftUI

// ADR 0011 D109
final class FixBarHost: NSView {
    let model = FixBarModel()
    var onPress: (() -> Void)?
    // ADR 0009 D3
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

    var barSize: CGSize {
        let margin = Brand.FixBar.shadowMargin
        let fitting = hosting.intrinsicContentSize
        return CGSize(width: fitting.width - margin * 2, height: fitting.height - margin * 2)
    }

    private var barRect: NSRect {
        bounds.insetBy(dx: Brand.FixBar.shadowMargin, dy: Brand.FixBar.shadowMargin)
    }

    // ADR 0011 D110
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
