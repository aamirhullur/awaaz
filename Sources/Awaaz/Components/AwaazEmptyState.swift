import SwiftUI

/// What a list says while it has nothing to show: a quiet symbol, a title and a line, centred,
/// in the same type wherever it appears.
struct AwaazEmptyState: View {
    let title: String
    let message: String?
    var symbol: String = Brand.Symbol.emptyList

    var body: some View {
        VStack(spacing: Brand.Spacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: Brand.EmptyState.symbolSize, weight: .light))
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(Brand.Card.rowTitle)
                .foregroundStyle(Brand.Color.textSecondary)
            if let message {
                Text(message)
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: Brand.EmptyState.maxWidth)
        .padding(.vertical, Brand.EmptyState.padding)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
