import SwiftUI

/// One of the Dictionary's lists in its card, the mock's .drow rows: column heads in small
/// capitals, then each pair, the heard side struck in amber (or Any spelling), the arrow, the
/// written side in blue, and a quiet line at the end, such as where the row came from. A click
/// selects a row and a double click edits it; the arrow keys move the selection, Return edits
/// and Delete removes while the list has focus. The selected or hovered row shows its Edit and
/// Remove buttons; VoiceOver reads each row as one element with the same two actions. The rows
/// sit in a lazy stack, each a `DictionaryListRow`, so a long list builds only the rows in
/// view.
struct DictionaryList<Item: Identifiable>: View {
    /// The column heads.
    struct Columns {
        let heard: String
        let written: String
        /// The quiet column at the end, Source or Why; nil for none.
        var trailing: String?
    }

    let title: String
    let footnote: String?
    let columns: Columns
    let items: [Item]
    /// The list's accessibility identifier; rows are `<identifier>.row.<id>`.
    let identifier: String
    let emptyTitle: String
    let emptyMessage: String
    /// The pair a row shows: nil heard reads Any spelling.
    let pair: (Item) -> (heard: String?, written: String)
    let trailing: (Item) -> DictionaryListRow.Trailing?
    /// Opens the edit sheet; nil where rows cannot be edited.
    let edit: ((Item) -> Void)?
    /// What Remove reads on a row, and its help.
    let removal: (Item) -> (title: String, help: String)
    let remove: (Item) -> Void
    /// A stable piece of the row's identifier.
    let rowKey: (Item) -> String

    @State private var selection: Item.ID?
    /// Whether the list is wide enough for its quiet column at the end.
    @State private var isWide = true

    var body: some View {
        AwaazCard(title, note: footnote.map(Text.init)) {
            if items.isEmpty {
                AwaazEmptyState(title: emptyTitle, message: emptyMessage)
            } else {
                head
                // Each row draws the hairline over it, so the stack holds nothing but rows.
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
        // A container of its own, so each row keeps its identifier under the list's.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    /// Whether the quiet column at the end shows: the list has one and the room for it.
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

    /// Removes a row and drops the selection with it.
    private func take(_ item: Item) {
        remove(item)
        if selection == item.id {
            selection = nil
        }
    }
}
