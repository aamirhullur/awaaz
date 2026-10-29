import AppKit
import SwiftUI

/// A take's final text in the Takes detail: 15 pt on 22 pt lines, selectable, sized to its
/// content inside the detail's scroll view. Selecting words with the mouse snaps them to whole
/// words and fades in the Fix bar over them; pressing it, pressing Return, or choosing Always
/// write as... from the context menu opens the fix popover at the selection. Once a fix lands,
/// the new words stay marked for a moment and fade, so it shows what changed.
struct TakeTextView: NSViewRepresentable {
    /// The take shown, so the Fix bar goes when another is selected.
    let takeID: UUID
    let text: String
    /// The words the lines under the text refer to, underlined with dots.
    var underlines: [NSRange] = []
    /// Take focus, once; the menu's Fix a Word asks for it.
    let focusRequested: Bool
    /// Called once the focus request is taken, so it is not taken again.
    let onFocused: () -> Void
    /// Makes a fix: Once, or Always, which also saves the replacement.
    let apply: (FixAWord, _ always: Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> TakeTextHost {
        let view = FixableTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.allowsUndo = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.setAccessibilityLabel("Take text")
        return TakeTextHost(textView: view)
    }

    func updateNSView(_ host: TakeTextHost, context: Context) {
        let view = host.textView
        let coordinator = context.coordinator
        coordinator.apply = apply
        view.onFix = { [weak view] fix, rect in
            guard let view else { return }
            coordinator.showPopover(for: fix, at: rect, in: view)
        }
        if coordinator.takeID != takeID {
            coordinator.takeID = takeID
            host.hideFixBar()
        }
        if view.string != text {
            coordinator.closePopover()
            host.hideFixBar()
            host.clearFixMark()
            view.setText(NSAttributedString(string: text, attributes: Self.attributes))
            if let fixed = coordinator.fixedRange(in: text) {
                host.markFix(fixed)
            }
            coordinator.fixAtLaunch(in: view)
            coordinator.underlines = []
        }
        if coordinator.underlines != underlines {
            coordinator.underlines = underlines
            Self.underline(underlines, in: view)
        }
        if focusRequested {
            view.wantsFocus = true
            Task { onFocused() }
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, nsView host: TakeTextHost, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: host.textView.height(forWidth: width))
    }

    /// Underlines `ranges` with dots in the hint colour, as the mock-up marks the words a line
    /// under the text refers to, and nothing else.
    private static func underline(_ ranges: [NSRange], in view: FixableTextView) {
        guard let storage = view.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.removeAttribute(.underlineStyle, range: all)
        storage.removeAttribute(.underlineColor, range: all)
        for range in ranges where NSMaxRange(range) <= storage.length {
            storage.addAttributes(
                [
                    .underlineStyle: NSUnderlineStyle.single.union(.patternDot).rawValue,
                    .underlineColor: NSColor(Brand.Color.textTertiary),
                ], range: range)
        }
        storage.endEditing()
    }

    /// The take text's font, colour and fixed leading, the glyphs centred on each line.
    private static var attributes: [NSAttributedString.Key: Any] {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.takeText)
        let leading = Brand.Font.Leading.takeText
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = leading
        paragraph.maximumLineHeight = leading
        let natural = NSLayoutManager().defaultLineHeight(for: font)
        return [
            .font: font,
            .foregroundColor: NSColor(Brand.Color.textPrimary),
            .paragraphStyle: paragraph,
            .baselineOffset: (leading - natural) / 2,
        ]
    }

    /// Owns the popover and the highlight that marks the heard words while it is open, and
    /// remembers a fix's new words until the text view takes the fixed text.
    final class Coordinator: NSObject, NSPopoverDelegate {
        var apply: ((FixAWord, Bool) -> Void)?
        /// The take the view last showed.
        var takeID: UUID?
        /// The underlines the text carries.
        var underlines: [NSRange] = []
        private var popover: NSPopover?
        private weak var textView: FixableTextView?
        private var marked: NSRange?
        /// The text a fix made and where its new words sit, until the text changes.
        private var fixed: (text: String, range: NSRange)?

        func showPopover(for fix: FixAWord, at rect: NSRect, in view: FixableTextView) {
            closePopover()
            let popover = NSPopover()
            popover.behavior = .transient
            popover.delegate = self
            let host = NSHostingController(
                rootView: FixAWordView(fix: fix) { [weak self] fix, always in
                    self?.finish(fix, always: always)
                })
            host.sizingOptions = .preferredContentSize
            popover.contentViewController = host
            self.popover = popover
            textView = view
            let heard = NSRange(fix.range, in: fix.text)
            mark(heard, in: view)
            // The selection would draw over the mark in its inactive grey once the popover has
            // the focus, so it steps aside to the end of the heard words.
            view.setSelectedRange(NSRange(location: NSMaxRange(heard), length: 0))
            popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        }

        func closePopover() {
            popover?.close()
        }

        /// `--fix-word`: once per launch, selects the words in the first text that has them and
        /// opens the popover on them.
        func fixAtLaunch(in view: FixableTextView) {
            guard let words = Self.launchWords, let found = view.string.range(of: words) else {
                return
            }
            Self.launchWords = nil
            let range = NSRange(found, in: view.string)
            Task {
                try? await Task.sleep(for: Self.launchFixDelay)
                view.window?.makeFirstResponder(view)
                view.setSelectedRange(range)
                guard let fix = view.selectedFix else { return }
                showPopover(for: fix, at: view.selectionRect, in: view)
            }
        }

        private static var launchWords = AppState.fixWordAtLaunch
        /// Long enough for the window to be up and laid out.
        private static let launchFixDelay: Duration = .seconds(1)

        func popoverDidClose(_ notification: Notification) {
            popover = nil
            unmark()
        }

        private func finish(_ fix: FixAWord?, always: Bool) {
            closePopover()
            guard let fix else { return }
            fixed = fix.fixedRange.map { (fix.fixedText, $0) }
            apply?(fix, always)
        }

        /// Where the new words sit when `text` is the text the last fix made, once; any other
        /// text drops the fix, since the take changed another way.
        func fixedRange(in text: String) -> NSRange? {
            defer { fixed = nil }
            guard let fixed, fixed.text == text else { return nil }
            return fixed.range
        }

        /// Keeps the heard words highlighted while the popover has the focus.
        private func mark(_ range: NSRange, in view: FixableTextView) {
            view.layoutManager?.addTemporaryAttribute(
                .backgroundColor, value: NSColor.selectedTextBackgroundColor,
                forCharacterRange: range)
            marked = range
        }

        private func unmark() {
            guard let marked, let layoutManager = textView?.layoutManager else { return }
            let length = layoutManager.textStorage?.length ?? 0
            let range = NSIntersectionRange(marked, NSRange(location: 0, length: length))
            layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
            self.marked = nil
        }
    }
}
