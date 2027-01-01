import AppKit
import SwiftUI

// ADR 0011 D317
struct ListSelectionHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> ListTableProbe {
        ListTableProbe { table in
            if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
        }
    }

    func updateNSView(_ view: ListTableProbe, context: Context) {
        view.find()
    }
}
