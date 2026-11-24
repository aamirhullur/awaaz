import AppKit
import SwiftUI

// ADR 0011 D317
struct ListSelectionHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> ListTableProbe {
        let probe = ListTableProbe()
        probe.found = { table in
            if table.selectionHighlightStyle != .none {
                table.selectionHighlightStyle = .none
            }
        }
        return probe
    }

    func updateNSView(_ view: ListTableProbe, context: Context) {
        view.find()
    }
}
