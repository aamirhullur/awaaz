import SwiftUI

/// The commands on several selected takes, floating over the journal's bottom: how many, then
/// Copy, Export... and Delete..., which asks first.
struct HistorySelectionBar: View {
    let count: Int
    let copy: () -> Void
    let export: () -> Void
    let delete: () -> Void

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: Brand.Journal.selectionBarRadius, style: .continuous)
        HStack(spacing: Brand.Spacing.sm) {
            Text("\(count) selected")
                .font(Brand.Control.font)
                .foregroundStyle(Brand.Color.textPrimary)
                .monospacedDigit()
                .padding(.trailing, Brand.Spacing.sm)
            Button("Copy", systemImage: Brand.Symbol.copy, action: copy)
                .buttonStyle(.awaaz)
                .keyboardShortcut("c")
                .accessibilityIdentifier("takes.selection.copy")
            Button("Export...", action: export)
                .buttonStyle(.awaaz)
                .accessibilityIdentifier("takes.selection.export")
            Button("Delete...", action: delete)
                .buttonStyle(.awaazDestructive)
                .accessibilityIdentifier("takes.selection.delete")
        }
        .padding(.leading, Brand.Spacing.lg)
        .padding(.trailing, Brand.Spacing.sm)
        .padding(.vertical, Brand.Spacing.sm - Brand.Panel.edgeWidth)
        .background(Brand.Color.floating, in: shape)
        .overlay { shape.strokeBorder(Brand.Color.floatingEdge, lineWidth: Brand.Panel.edgeWidth) }
        .shadow(
            color: .black.opacity(Brand.Journal.selectionBarShadowOpacity),
            radius: Brand.Journal.selectionBarShadowRadius, y: Brand.Journal.cardShadowOffset * 3
        )
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("takes.selection")
    }
}
