import AppKit
import SwiftUI

struct ChoiceMenu: View {
    struct Choice {
        let title: String
        let identifier: String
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
            item.identifier = NSUserInterfaceItemIdentifier(choice.identifier)
            menu.addItem(item)
        }
        // ADR 0012 D69
        ModalLoop.show(menu, at: NSPoint(x: 0, y: -Brand.Spacing.xs), in: view)
    }
}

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

// ADR 0011 D134
final class MenuAction: NSObject {
    private let perform: () -> Void

    init(_ perform: @escaping () -> Void) {
        self.perform = perform
    }

    @objc func run() {
        perform()
    }

    static func item(_ title: String, perform: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(perform)
        let item = NSMenuItem(title: title, action: #selector(run), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }
}
