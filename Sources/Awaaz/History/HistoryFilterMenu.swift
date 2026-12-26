import AppKit
import SwiftUI

// ADR 0011 D133
struct HistoryFilterMenu: View {
    let model: HistoryModel
    @State private var anchor = MenuAnchor.Holder()

    var body: some View {
        let _ = BenchCount.hit("HistoryFilterMenu")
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

    private var title: String {
        model.chips.first { $0.filter == model.filter }?.menuTitle
            ?? HistoryChip(filter: .all, count: 0).menuTitle
    }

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
        // ADR 0012 D69
        ModalLoop.show(menu, at: NSPoint(x: 0, y: below), in: view)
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
