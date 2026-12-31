import SwiftUI

struct AwaazEmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: Brand.Spacing.sm) {
            Image(systemName: Brand.Symbol.emptyList)
                .font(.system(size: Brand.EmptyState.symbolSize, weight: .light))
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(Brand.Card.rowTitle)
                .foregroundStyle(Brand.Color.textSecondary)
            Text(message)
                .font(Brand.Card.rowDetail)
                .foregroundStyle(Brand.Color.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: Brand.EmptyState.maxWidth)
        .padding(.vertical, Brand.EmptyState.padding)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
