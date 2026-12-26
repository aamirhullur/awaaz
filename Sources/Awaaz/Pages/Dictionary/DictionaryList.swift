import SwiftUI

// ADR 0011 D204
struct DictionaryList<Item: Identifiable>: View {
    struct Columns {
        let heard: String
        let written: String
        var trailing: String?
    }

    let title: String
    let footnote: String?
    let columns: Columns
    let items: [Item]
    let identifier: String
    let emptyTitle: String
    let emptyMessage: String
    let pair: (Item) -> (heard: String?, written: String)
    let trailing: (Item) -> DictionaryListRow.Trailing?
    let edit: ((Item) -> Void)?
    let removal: (Item) -> (title: String, help: String)
    let remove: (Item) -> Void
    let rowKey: (Item) -> String

    @State private var selection: Item.ID?
    @State private var isWide = true

    var body: some View {
        let _ = BenchCount.hit("DictionaryList")
        AwaazCard(title, note: footnote.map(Text.init)) {
            if items.isEmpty {
                AwaazEmptyState(title: emptyTitle, message: emptyMessage)
            } else {
                head
                // ADR 0011 D205
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        row(item)
                            .equatable()
                    }
                }
                .focusable()
                .onMoveCommand(perform: move)
                .onKeyPress(.return) {
                    guard let edit, let item = selectedItem else { return .ignored }
                    edit(item)
                    return .handled
                }
                .onDeleteCommand {
                    if let item = selectedItem {
                        take(item)
                    }
                }
            }
        } accessory: {
            Text(items.count, format: .number)
                .font(Brand.Font.monoMeta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width >= Brand.Window.dictionaryTrailingMinListWidth
        } action: { fits in
            isWide = fits
        }
        // ADR 0011 D206
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private var showsTrailing: Bool {
        columns.trailing != nil && isWide
    }

    private var head: some View {
        DictionaryCells(showsArrow: false, showsTrailing: showsTrailing) {
            columnHead(columns.heard)
        } written: {
            columnHead(columns.written)
        } trailing: {
            columnHead(columns.trailing ?? "")
        } actions: {
            Color.clear.frame(height: 0)
        }
        .padding(.vertical, Brand.Spacing.sm)
        .accessibilityHidden(true)
    }

    private func columnHead(_ text: String) -> some View {
        Text(text)
            .font(Brand.Card.columnHead)
            .tracking(Brand.Card.columnHeadTracking)
            .textCase(.uppercase)
            .foregroundStyle(Brand.Color.textTertiary)
            .lineLimit(1)
    }

    private func row(_ item: Item) -> DictionaryListRow {
        let pair = pair(item)
        let removal = removal(item)
        return DictionaryListRow(
            heard: pair.heard, written: pair.written, trailing: trailing(item),
            showsTrailing: showsTrailing, isSelected: selection == item.id,
            identifier: "\(identifier).row.\(rowKey(item))", removalTitle: removal.title,
            removalHelp: removal.help,
            select: { selection = item.id },
            edit: edit.map { edit in { edit(item) } },
            remove: { take(item) })
    }

    private var selectedItem: Item? {
        items.first { $0.id == selection }
    }

    private func move(_ direction: MoveCommandDirection) {
        let index = items.firstIndex { $0.id == selection }
        switch direction {
        case .up:
            let next = index.map { max($0 - 1, 0) } ?? items.count - 1
            selection = items[next].id
        case .down:
            let next = index.map { min($0 + 1, items.count - 1) } ?? 0
            selection = items[next].id
        default:
            break
        }
    }

    private func take(_ item: Item) {
        remove(item)
        if selection == item.id {
            selection = nil
        }
    }
}
