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
        // ADR 0011 D398
        TitleFirst(spacing: Brand.Spacing.lg) {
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
        }
        .padding(.bottom, Brand.PageHeader.bottom)
    }
}

// ADR 0011 D398
struct TitleFirst: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let (title, actions) = sizes(width: proposal.width, subviews)
        let width = proposal.width ?? title.width + spacing + actions.width
        return CGSize(width: width, height: max(title.height, actions.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard subviews.count == 2 else { return }
        let (_, actions) = sizes(width: bounds.width, subviews)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading,
            proposal: ProposedViewSize(
                width: max(0, bounds.width - spacing - actions.width), height: nil))
        subviews[1].place(
            at: CGPoint(x: bounds.maxX, y: bounds.maxY), anchor: .bottomTrailing,
            proposal: ProposedViewSize(actions))
    }

    private func sizes(width: CGFloat?, _ subviews: Subviews) -> (title: CGSize, actions: CGSize) {
        let title = subviews[0].sizeThatFits(.unspecified)
        let ideal = subviews[1].sizeThatFits(.unspecified)
        guard let width else { return (title, ideal) }
        let room = max(0, width - title.width - spacing)
        guard ideal.width > room else { return (title, ideal) }
        return (title, subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil)))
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
