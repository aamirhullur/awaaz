import AppKit

// ADR 0009 D40
final class FixableTextView: NSTextView {
    var onFix: ((FixAWord, NSRect) -> Void)?
    var onMouseSelection: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onEscape: (() -> Bool)?
    var onResign: (() -> Void)?
    private var isSelectingWithMouse = false
    private var keyObserver: NotificationCenter.ObservationToken?
    var wantsFocus = false {
        didSet { focusIfWanted() }
    }

    var selectedFix: FixAWord? {
        FixAWord(text: string, selection: selectedRange())
    }

    var selectionRect: NSRect {
        guard let layoutManager, let textContainer else { return bounds }
        let glyphs = layoutManager.glyphRange(
            forCharacterRange: selectedRange(), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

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

    func setText(_ text: NSAttributedString) {
        textStorage?.setAttributedString(text)
        measured = nil
    }

    // ADR 0011 D116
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

    private var measured: (width: CGFloat, height: CGFloat)?

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        textContainer?.containerSize = NSSize(
            width: newSize.width, height: .greatestFiniteMagnitude)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        stopWaitingForKey()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusIfWanted()
    }

    // ADR 0009 D41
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

    // ADR 0011 D117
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
        // ADR 0011 D118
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

    private func focusIfWanted() {
        guard wantsFocus, let window else { return }
        wantsFocus = false
        stopWaitingForKey()
        if window.isKeyWindow {
            window.makeFirstResponder(self)
            return
        }
        keyObserver = NotificationCenter.default.addObserver(of: window, for: .didBecomeKey) {
            [weak self] message in
            guard let self else { return }
            self.stopWaitingForKey()
            message.window.makeFirstResponder(self)
        }
    }

    private func stopWaitingForKey() {
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
        }
        keyObserver = nil
    }

    // ADR 0009 D42
    private static let returnKeys: Set<UInt16> = [36, 76]
    private static let escapeKey: UInt16 = 53
}

// ADR 0011 D119
final class TakeTextHost: NSView {
    let textView: FixableTextView
    private var mark: FixMarkView?
    private var bar: FixBarHost?
    private var scrollObserver: NSObjectProtocol?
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
        // ADR 0011 D120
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

    // ADR 0011 D121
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
        // ADR 0011 D122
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

    func clearFixMark() {
        guard let mark else { return }
        self.mark = nil
        mark.layer?.removeAnimation(forKey: Self.fadeKey)
        mark.removeFromSuperview()
    }

    private static let fadeKey = "fixMark"
}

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

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
