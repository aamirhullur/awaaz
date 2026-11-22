import AppKit
import SwiftUI

struct TakeTextView: NSViewRepresentable {
    let takeID: UUID
    let text: String
    var underlines: [NSRange] = []
    let focusRequested: Bool
    let onFocused: () -> Void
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

    // ADR 0009 D50
    final class Coordinator: NSObject, NSPopoverDelegate {
        var apply: ((FixAWord, Bool) -> Void)?
        var takeID: UUID?
        var underlines: [NSRange] = []
        private var popover: NSPopover?
        private weak var textView: FixableTextView?
        private var marked: NSRange?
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
            // ADR 0011 D168
            view.setSelectedRange(NSRange(location: NSMaxRange(heard), length: 0))
            popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        }

        func closePopover() {
            popover?.close()
        }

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

        // ADR 0009 D51
        func fixedRange(in text: String) -> NSRange? {
            defer { fixed = nil }
            guard let fixed, fixed.text == text else { return nil }
            return fixed.range
        }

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
