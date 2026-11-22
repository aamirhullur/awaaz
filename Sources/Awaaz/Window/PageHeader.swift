import SwiftUI

struct PageHeader<Title: View, Actions: View>: View {
    let subtitle: Text?
    let title: Title
    let actions: Actions

    init(
        subtitle: Text? = nil, @ViewBuilder title: () -> Title,
        @ViewBuilder actions: () -> Actions
    ) {
        self.subtitle = subtitle
        self.title = title()
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: Brand.Spacing.lg) {
            VStack(alignment: .leading, spacing: 0) {
                title
                    .font(Brand.PageHeader.title)
                    .tracking(Brand.PageHeader.titleTracking)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    subtitle
                        .font(Brand.PageHeader.subtitle)
                        .monospacedDigit()
                        .foregroundStyle(Brand.Color.textSecondary)
                        .padding(.top, Brand.PageHeader.subtitleGap)
                        .accessibilityIdentifier("page.subtitle")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Brand.PageHeader.actionsGap) {
                actions
            }
            .fixedSize()
        }
        .padding(.bottom, Brand.PageHeader.bottom)
    }
}

extension PageHeader where Actions == EmptyView {
    init(subtitle: Text? = nil, @ViewBuilder title: () -> Title) {
        self.init(subtitle: subtitle, title: title) { EmptyView() }
    }
}

extension PageHeader where Title == Text {
    init(
        _ title: String, subtitle: Text? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(subtitle: subtitle, title: { Text(title) }, actions: actions)
    }
}

extension PageHeader where Title == Text, Actions == EmptyView {
    init(_ title: String, subtitle: Text? = nil) {
        self.init(subtitle: subtitle, title: { Text(title) }) { EmptyView() }
    }
}

#Preview("Header with an action") {
    PageHeader("Dictionary", subtitle: Text("7 words")) {
        Button("Add a Word", systemImage: Brand.Symbol.add) {}
    }
    .padding(Brand.Window.pageMargin)
    .frame(width: 700)
    .background(Brand.Color.background)
}
