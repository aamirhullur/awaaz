import AppKit
import SwiftUI

/// Turns off the table's own selection highlight for a List, so its rows draw their selection
/// themselves, in the brand's colors and shapes. Put behind a row, it finds the table above
/// it; put behind the List itself, it finds the table lying over it, which costs a long list
/// one view instead of one a row (measured 2026-10-07 on Takes: a tenth of scrolling and a
/// fifth of opening the page).
struct ListSelectionHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe {
        Probe()
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.apply()
    }

    final class Probe: NSView {
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        override func layout() {
            super.layout()
            apply()
        }

        func apply() {
            var view = superview
            while let current = view {
                if let table = current as? NSTableView {
                    turnOff(table)
                    return
                }
                view = current.superview
            }
            // Behind a List: no table above, so the one lying over this view, looked for until
            // it is found and again only if it leaves the window.
            guard covered?.window == nil || covered?.window !== window else { return }
            guard let content = window?.contentView, !bounds.isEmpty else { return }
            let own = convert(bounds, to: nil)
            for table in Self.tables(in: content) {
                let scroll = table.enclosingScrollView ?? table
                let overlap = scroll.convert(scroll.bounds, to: nil).intersection(own)
                if overlap.width * overlap.height > own.width * own.height / 2 {
                    turnOff(table)
                    covered = table
                }
            }
        }

        /// The table found over this view.
        private weak var covered: NSTableView?

        private func turnOff(_ table: NSTableView) {
            if table.selectionHighlightStyle != .none {
                table.selectionHighlightStyle = .none
            }
        }

        private static func tables(in view: NSView) -> [NSTableView] {
            if let table = view as? NSTableView { return [table] }
            return view.subviews.flatMap(tables(in:))
        }
    }
}
