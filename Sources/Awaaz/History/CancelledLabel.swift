import SwiftUI

// ADR 0001 D83
struct CancelledLabel: View {
    var body: some View {
        HStack(spacing: Brand.Spacing.xs) {
            Image(systemName: Brand.Symbol.cancelled)
                .accessibilityHidden(true)
            Text("Cancelled")
        }
        .help("You cancelled this take, so it was not pasted")
    }
}
