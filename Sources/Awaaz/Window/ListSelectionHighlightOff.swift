import AppKit
import SwiftUI

// ADR 0011 D317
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
            // ADR 0011 D318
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
