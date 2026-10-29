import SwiftUI

/// One row of a Dictionary list under its hairline: the pair, the quiet line at its end, and
/// its Edit and Remove buttons while it is selected or hovered. A view of its own, equal while
/// what it shows is, so a hover, a selection or a search redraws the rows it changes and no
/// others.
struct DictionaryListRow: View, Equatable {
    /// The quiet line at a row's end.
    struct Trailing: Equatable {
        let text: String
        var help: String?
        /// A step brighter, as a learned row's source is.
        var emphasized = false
    }

    /// The heard side; nil reads Any spelling.
    let heard: String?
    let written: String
    let trailing: Trailing?
    /// Whether the list shows its quiet column at the end.
    let showsTrailing: Bool
    let isSelected: Bool
    /// The row's accessibility identifier; its buttons are `<identifier>.edit` and `.remove`.
    let identifier: String
    /// What Remove reads on the row, and its help.
    let removalTitle: String
    let removalHelp: String
    let select: () -> Void
    /// Opens the edit sheet; nil where rows cannot be edited.
    let edit: (() -> Void)?
    let remove: () -> Void

    @State private var isHovered = false

    /// Whether two rows show the same; what they run when used is not compared.
    static func == (lhs: DictionaryListRow, rhs: DictionaryListRow) -> Bool {
        lhs.heard == rhs.heard && lhs.written == rhs.written && lhs.trailing == rhs.trailing
            && lhs.showsTrailing == rhs.showsTrailing && lhs.isSelected == rhs.isSelected
            && lhs.identifier == rhs.identifier && lhs.removalTitle == rhs.removalTitle
            && lhs.removalHelp == rhs.removalHelp && (lhs.edit == nil) == (rhs.edit == nil)
    }

    var body: some View {
        let shows = isSelected || isHovered
        VStack(spacing: 0) {
            AwaazCardDivider(inset: 0)
            DictionaryCells(showsTrailing: showsTrailing) {
                if let heard {
                    DictionaryMark(text: heard, side: .heard)
                } else {
                    Text("Any spelling")
                        .foregroundStyle(Brand.Color.textTertiary)
                        .lineLimit(1)
                }
            } written: {
                DictionaryMark(text: written, side: .written)
            } trailing: {
                Text(trailing?.text ?? "")
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(
                        trailing?.emphasized == true
                            ? Brand.Color.textSecondary : Brand.Color.textTertiary
                    )
                    .lineLimit(1)
                    .help(trailing?.help ?? trailing?.text ?? "")
            } actions: {
                // Built only while they show: two buttons a row, each with its help, were most
                // of what a row cost to scroll in.
                if shows {
                    HStack(spacing: 0) {
                        if let edit {
                            Button("Edit", systemImage: Brand.Symbol.edit, action: edit)
                                .help("Edit")
                                .accessibilityIdentifier("\(identifier).edit")
                        }
                        Button(removalTitle, systemImage: Brand.Symbol.removeRow, action: remove)
                            .help(removalHelp)
                            .accessibilityIdentifier("\(identifier).remove")
                    }
                    .buttonStyle(.awaazIcon)
                } else {
                    // Keeps the column, so the pair stays under its heads.
                    Color.clear.frame(height: 0)
                }
            }
            .font(Brand.Font.settingsBody)
            .padding(.vertical, Brand.Spacing.xs)
            .frame(minHeight: Brand.Window.dictionaryRowHeight)
            .background(AwaazRowBackground(isSelected: isSelected, isHovered: isHovered))
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture(perform: select)
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    edit?()
                }
            )
            .contextMenu {
                if let edit {
                    Button("Edit...", action: edit)
                }
                Button(removalTitle, action: remove)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
            .accessibilityActions {
                if let edit {
                    Button("Edit", action: edit)
                }
                Button(removalTitle, action: remove)
            }
            .accessibilityIdentifier(identifier)
        }
    }

    private var label: String {
        let base = "\(heard ?? "Any spelling"), written as \(written)"
        guard let text = trailing?.text, !text.isEmpty else { return base }
        return "\(base). \(text)"
    }
}
