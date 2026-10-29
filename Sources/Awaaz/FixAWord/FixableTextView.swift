import AppKit

/// A take's final text as AppKit draws it, selectable and not editable, so the selection can be
/// read and anchored to: Return with words selected, or Always write as... in the context menu,
/// asks for the fix popover through `onFix`. A selection made with the mouse snaps to whole
/// words and, once the mouse is up, is offered to the Fix bar through `onMouseSelection`.
final class FixableTextView: NSTextView {
    /// Opens the popover for the selected words.
    var onFix: ((FixAWord, NSRect) -> Void)?
    /// The mouse came up after selecting, or placing the caret.
    var onMouseSelection: (() -> Void)?
    /// The selection changed, whatever changed it.
    var onSelectionChange: (() -> Void)?
    /// Escape was pressed; true when it was used, so the text view does nothing more with it.
    var onEscape: (() -> Bool)?
    /// The text view gave up the keyboard focus.
    var onResign: (() -> Void)?
    /// While the mouse is down selecting, when a selection snaps to whole words as it grows.
    private var isSelectingWithMouse = false
    /// Takes focus once the view is in a window, for the menu's Fix a Word.
    var wantsFocus = false {
        didSet { focusIfWanted() }
    }

    /// The fix the selection allows, if any: words within one line of the text.
    var selectedFix: FixAWord? {
        FixAWord(text: string, selection: selectedRange())
    }

    /// The selection's rectangle in this view, for the popover's arrow.
    var selectionRect: NSRect {
        guard let layoutManager, let textContainer else { return bounds }
        let glyphs = layoutManager.glyphRange(
            forCharacterRange: selectedRange(), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// The rectangles, one per line, that `range` of the text covers, in this view, as the
    /// selection would fill them.
    func enclosingRects(forCharacterRange range: NSRange) -> [NSRect] {
        guard let layoutManager, let textContainer else { return [] }
        layoutManager.ensureLayout(for: textContainer)
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphs,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            rects.append(
                rect.offsetBy(dx: self.textContainerOrigin.x, dy: self.textContainerOrigin.y))
        }
        return rects
    }

    /// Replaces the text, which the next measurement reads afresh.
    func setText(_ text: NSAttributedString) {
        textStorage?.setAttributedString(text)
        measured = nil
    }

    /// The height the text needs at `width`, every line at the take text's leading. Measured
    /// with a layout of its own: the view's layout manager answers for its previous width when
    /// asked right after its container changes.
    func height(forWidth width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let container = NSTextContainer(
            size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = textContainer?.lineFragmentPadding ?? 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        let storage = NSTextStorage(attributedString: attributedString())
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let height = ceil(layout.usedRect(for: container).height)
        measured = (width, height)
        return height
    }

    /// The last measurement, until the text changes.
    private var measured: (width: CGFloat, height: CGFloat)?

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        textContainer?.containerSize = NSSize(
            width: newSize.width, height: .greatestFiniteMagnitude)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusIfWanted()
    }

    /// Tracks the mouse until it comes up, as NSTextView does, then snaps what was selected to
    /// whole words; a double-click has selected a word already.
    override func mouseDown(with event: NSEvent) {
        isSelectingWithMouse = true
        super.mouseDown(with: event)
        isSelectingWithMouse = false
        let selected = selectedRange()
        let snapped = WordSnap.range(selected, in: string)
        if snapped != selected {
            setSelectedRange(snapped)
        }
        onMouseSelection?()
    }

    override func selectionRange(
        forProposedRange proposedCharRange: NSRange, granularity: NSSelectionGranularity
    ) -> NSRange {
        let range = super.selectionRange(
            forProposedRange: proposedCharRange, granularity: granularity)
        guard isSelectingWithMouse, granularity == .selectByCharacter else { return range }
        return WordSnap.range(range, in: string)
    }

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        onSelectionChange?()
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            onResign?()
        }
        return resigned
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == Self.escapeKey, modifiers.isEmpty, onEscape?() == true {
            return
        }
        if Self.returnKeys.contains(event.keyCode), modifiers.subtracting(.numericPad).isEmpty,
            let fix = selectedFix
        {
            onFix?(fix, selectionRect)
            return
        }
        super.keyDown(with: event)
    }

    /// Cmd+C copies the selected words, ahead of the toolbar's Copy of the whole take.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers == "c",
            window?.firstResponder === self, selectedRange().length > 0
        {
            copy(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // A copy, since the text view's menu can be a shared default.
        let menu = super.menu(for: event)?.copy() as? NSMenu ?? NSMenu()
        let item = NSMenuItem(
            title: "Always write as...", action: #selector(alwaysWriteAs(_:)), keyEquivalent: "")
        item.target = self
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(alwaysWriteAs(_:)) {
            return selectedFix != nil
        }
        return super.validateMenuItem(menuItem)
    }

    @objc private func alwaysWriteAs(_ sender: Any?) {
        guard let fix = selectedFix else { return }
        onFix?(fix, selectionRect)
    }

    /// Asks for the focus a moment after the window has it, since a window that is opening
    /// settles its own first responder first.
    private func focusIfWanted() {
        guard wantsFocus, window != nil else { return }
        wantsFocus = false
        Task { [weak self] in
            try? await Task.sleep(for: Self.focusDelay)
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }

    /// How long focusing waits for an opening window to settle.
    private static let focusDelay: Duration = .milliseconds(150)

    /// Return, and Enter on the numeric keypad.
    private static let returnKeys: Set<UInt16> = [36, 76]
    /// Escape.
    private static let escapeKey: UInt16 = 53
}

/// The take text over the mark that shows which words a fix just changed. The mark is a view
/// under the text view, which draws no background, so it sits under the glyphs like a selection
/// and the words stay legible; being a sibling of the text, it scrolls with it. The host also
/// puts up the Fix bar over words selected with the mouse, in the detail's scroll view so it
/// can sit over the lines around the text, and takes it down when the selection goes.
final class TakeTextHost: NSView {
    let textView: FixableTextView
    /// The mark over the fixed words, while it holds and fades.
    private var mark: FixMarkView?
    /// The Fix bar, once words have been selected.
    private var bar: FixBarHost?
    /// Watches for a scroll while the bar is up.
    private var scrollObserver: NSObjectProtocol?
    /// Watches for a click anywhere but the bar while it is up.
    private var clickMonitor: Any?

    init(textView: FixableTextView) {
        self.textView = textView
        super.init(frame: .zero)
        textView.autoresizingMask = [.width, .height]
        addSubview(textView)
        textView.onMouseSelection = { [weak self] in self?.showFixBar() }
        textView.onSelectionChange = { [weak self] in self?.hideFixBar() }
        textView.onResign = { [weak self] in self?.hideFixBar() }
        textView.onEscape = { [weak self] in
            guard let self, self.bar?.isShown == true else { return false }
            self.hideFixBar()
            return true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("TakeTextHost is made in code")
    }

    override var isFlipped: Bool {
        true
    }

    override func setFrameSize(_ newSize: NSSize) {
        // A new width wraps the lines again, so the mark and the bar would be on other words.
        if newSize.width != frame.width {
            clearFixMark()
            hideFixBar()
        }
        super.setFrameSize(newSize)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            hideFixBar()
            bar?.removeFromSuperview()
            bar = nil
        }
    }

    /// Fades the Fix bar in over the selected words, when they are words a fix can be made to:
    /// above them, or below when the pane has no room above, inside the pane's width.
    func showFixBar() {
        guard window != nil, textView.selectedFix != nil else { return }
        let scrollView = enclosingScrollView
        let container: NSView = scrollView ?? self
        let bar = self.bar ?? makeBar()
        if bar.superview !== container {
            bar.removeFromSuperview()
            container.addSubview(bar)
        }
        var shown = container.visibleRect
        if let scrollView {
            shown.origin.y += scrollView.contentInsets.top
            shown.size.height -= scrollView.contentInsets.top
        }
        let placement = FixBarPlacement(
            selection: textView.selectionRect, size: bar.barSize,
            bounds: textView.convert(shown, from: container), gap: Brand.FixBar.gap,
            margin: Brand.FixBar.margin, arrowInset: Brand.FixBar.arrowInset)
        bar.show(placement, at: container.convert(placement.frame, from: textView))
        watch(scrollView)
    }

    /// Fades the Fix bar out: the selection changed or went, the text scrolled, Escape, a click
    /// elsewhere, or another take.
    func hideFixBar() {
        guard let bar, bar.isShown else { return }
        bar.hide()
        stopWatching()
    }

    private func makeBar() -> FixBarHost {
        let bar = FixBarHost()
        bar.onPress = { [weak self] in
            guard let self, let fix = self.textView.selectedFix else { return }
            let rect = self.textView.selectionRect
            self.hideFixBar()
            self.textView.onFix?(fix, rect)
        }
        self.bar = bar
        return bar
    }

    /// Takes the bar down on a scroll of the pane, and on a click anywhere but the bar; a click
    /// in the text puts it back up if words are still selected when the mouse comes up.
    private func watch(_ scrollView: NSScrollView?) {
        stopWatching()
        if let clipView = scrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideFixBar() }
            }
        }
        clickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, let bar = self.bar, let container = bar.superview else { return event }
            let point = container.convert(event.locationInWindow, from: nil)
            if event.window !== self.window || bar.hitTest(point) == nil {
                self.hideFixBar()
            }
            return event
        }
    }

    private func stopWatching() {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
        scrollObserver = nil
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        clickMonitor = nil
    }

    /// Marks `range` of the text in the selection colour, holds it for the Inserted state's
    /// hold, fades it out with the fix mark's ease and removes it. Opacity only, so Reduce
    /// motion leaves it as it is.
    func markFix(_ range: NSRange) {
        clearFixMark()
        let rects = textView.enclosingRects(forCharacterRange: range)
        guard !rects.isEmpty else { return }
        let mark = FixMarkView(frame: bounds, rects: rects)
        mark.autoresizingMask = [.width, .height]
        addSubview(mark, positioned: .below, relativeTo: textView)
        self.mark = mark
        guard let layer = mark.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = Brand.Motion.fixMarkDuration
        let (x1, y1, x2, y2) = Brand.Motion.easeOutControlPoints
        fade.timingFunction = CAMediaTimingFunction(controlPoints: x1, y1, x2, y2)
        fade.beginTime =
            layer.convertTime(CACurrentMediaTime(), from: nil)
            + Brand.Timing.insertedHold.seconds
        // Fully drawn through the hold, before the fade begins.
        fade.fillMode = .backwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak mark] in
            guard let self, let mark, self.mark === mark else { return }
            self.clearFixMark()
        }
        mark.alphaValue = 0
        layer.add(fade, forKey: Self.fadeKey)
        CATransaction.commit()
    }

    /// Removes the mark at once: the text changed, or the view shows another take.
    func clearFixMark() {
        guard let mark else { return }
        self.mark = nil
        mark.layer?.removeAnimation(forKey: Self.fadeKey)
        mark.removeFromSuperview()
    }

    private static let fadeKey = "fixMark"
}

/// The selection-coloured rectangles behind the words a fix changed, one per line they cover.
private final class FixMarkView: NSView {
    private let rects: [NSRect]

    init(frame: NSRect, rects: [NSRect]) {
        self.rects = rects
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FixMarkView is made in code")
    }

    override var isFlipped: Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.selectedTextBackgroundColor.setFill()
        for rect in rects {
            rect.fill()
        }
    }

    /// The text view above takes every click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
