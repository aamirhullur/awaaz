import AppKit
import SwiftUI

struct DictionaryChoiceMenu: View {
    struct Choice {
        let title: String
        let key: String
        let isOn: Bool
        var isSetApart = false
        let pick: () -> Void
    }

    let label: String
    let title: String
    let identifier: String
    let choices: [Choice]
    @State private var anchor = MenuAnchor.Holder()

    var body: some View {
        let _ = BenchCount.hit("DictionaryChoiceMenu")
        Button(action: show) {
            HStack(spacing: Brand.Spacing.sm) {
                Text(title)
                Image(systemName: Brand.Symbol.filterChevron)
                    .font(Brand.Journal.chevron)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.awaaz)
        .background { MenuAnchor(holder: anchor) }
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(title)
        .accessibilityIdentifier(identifier)
    }

    private func show() {
        guard let view = anchor.view else { return }
        let menu = NSMenu()
        for choice in choices {
            if choice.isSetApart {
                menu.addItem(.separator())
            }
            let item = MenuAction.item(choice.title, perform: choice.pick)
            item.state = choice.isOn ? .on : .off
            item.identifier = NSUserInterfaceItemIdentifier("\(identifier).\(choice.key)")
            menu.addItem(item)
        }
        let below = view.isFlipped ? view.bounds.maxY + Brand.Spacing.xs : -Brand.Spacing.xs
        // ADR 0012 D69
        ModalLoop.show(menu, at: NSPoint(x: 0, y: below), in: view)
    }
}
