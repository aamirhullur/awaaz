import AppKit
import SwiftUI

/// The Takes header's filter, a button in the app's own chrome that opens a menu: All apps,
/// then one choice per app used on the shown day with its count, then Did not land when any
/// of the day's takes did not. It narrows the list.
struct HistoryFilterMenu: View {
    let model: HistoryModel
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
        .accessibilityLabel("Show")
        .accessibilityValue(title)
        .accessibilityIdentifier("takes.filter")
    }

    /// The choice in force, as the menu names it.
    private var title: String {
        model.chips.first { $0.filter == model.filter }?.menuTitle
            ?? HistoryChip(filter: .all, count: 0).menuTitle
    }

    /// Opens the menu under the button, the choice in force checked.
    private func show() {
        guard let view = anchor.view else { return }
        let menu = NSMenu()
        for chip in model.chips {
            if chip.filter == .missed {
                menu.addItem(.separator())
            }
            let item = MenuAction.item(chip.menuTitle) { [model] in
                model.filter = chip.filter
            }
            item.state = chip.filter == model.filter ? .on : .off
            item.identifier = NSUserInterfaceItemIdentifier(
                "takes.chip." + chip.accessibilityKey)
            menu.addItem(item)
        }
        let below = view.isFlipped ? view.bounds.maxY + Brand.Spacing.xs : -Brand.Spacing.xs
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: view)
    }
}

/// An invisible view behind a control, kept so a menu can open at the control.
struct MenuAnchor: NSViewRepresentable {
    final class Holder {
        weak var view: NSView?
    }

    let holder: Holder

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        holder.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        holder.view = view
    }
}

/// What a menu item runs: a closure behind a target and action. The item keeps it alive as
/// its represented object.
final class MenuAction: NSObject {
    private let perform: () -> Void

    init(_ perform: @escaping () -> Void) {
        self.perform = perform
    }

    @objc func run() {
        perform()
    }

    /// A menu item titled `title` that runs `perform`.
    static func item(_ title: String, perform: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(perform)
        let item = NSMenuItem(title: title, action: #selector(run), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }
}
