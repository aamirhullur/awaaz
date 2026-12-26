import SwiftUI

// ADR 0011 D207
struct DictionaryListRow: View, Equatable {
    struct Trailing: Equatable {
        let text: String
        var help: String?
        var emphasized = false
    }

    let heard: String?
    let written: String
    let trailing: Trailing?
    let showsTrailing: Bool
    let isSelected: Bool
    let identifier: String
    let removalTitle: String
    let removalHelp: String
    let select: () -> Void
    let edit: (() -> Void)?
    let remove: () -> Void

    @State private var isHovered = false

    static func == (lhs: DictionaryListRow, rhs: DictionaryListRow) -> Bool {
        lhs.heard == rhs.heard && lhs.written == rhs.written && lhs.trailing == rhs.trailing
            && lhs.showsTrailing == rhs.showsTrailing && lhs.isSelected == rhs.isSelected
            && lhs.identifier == rhs.identifier && lhs.removalTitle == rhs.removalTitle
            && lhs.removalHelp == rhs.removalHelp && (lhs.edit == nil) == (rhs.edit == nil)
    }

    var body: some View {
        let _ = BenchCount.hit("DictionaryListRow")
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
                // ADR 0011 D208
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
                    // ADR 0011 D209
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
