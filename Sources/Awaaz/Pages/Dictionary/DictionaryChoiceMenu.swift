import AppKit
import SwiftUI

/// A menu in the Dictionary's header, drawn as the Takes header's filter is: a button in the
/// app's own chrome reading the choice in force, which opens a menu of the choices with that
/// one checked. The filter and the sort are each one.
struct DictionaryChoiceMenu: View {
    /// One choice in the menu.
    struct Choice {
        let title: String
        /// The choice's part of its menu item's identifier.
        let key: String
        let isOn: Bool
        /// Whether a separator sits over the choice.
        var isSetApart = false
        let pick: () -> Void
    }

    /// What the menu is for, Show or Sort, read by VoiceOver before the choice in force.
    let label: String
    /// The choice in force.
    let title: String
    /// The button's accessibility identifier; a choice is `<identifier>.<key>`.
    let identifier: String
    let choices: [Choice]
    @State private var anchor = MenuAnchor.Holder()

    var body: some View {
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

    /// Opens the menu under the button, the choice in force checked.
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
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: view)
    }
}
