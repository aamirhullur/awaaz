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
    var isAtTop = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let fit = measure(width: proposal.width, subviews)
        let width = proposal.width ?? fit.title.width + spacing + fit.actions.width
        return CGSize(width: width, height: max(fit.title.height, fit.actions.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard subviews.count == 2 else { return }
        let fit = measure(width: bounds.width, subviews)
        let frames = Self.frames(in: bounds, title: fit.title, actions: fit.actions)
        subviews[0].place(at: frames.title.origin, anchor: .topLeading, proposal: fit.across)
        let top = isAtTop ? bounds.minY : frames.actions.minY
        subviews[1].place(
            at: CGPoint(x: frames.actions.minX, y: top), anchor: .topLeading,
            proposal: ProposedViewSize(fit.actions))
    }

    // ADR 0011 D399
    static func frames(
        in bounds: CGRect, title: CGSize, actions: CGSize
    ) -> (title: CGRect, actions: CGRect) {
        (
            CGRect(origin: CGPoint(x: bounds.minX, y: bounds.minY), size: title),
            CGRect(
                origin: CGPoint(x: bounds.maxX - actions.width, y: bounds.maxY - actions.height),
                size: actions)
        )
    }

    private func measure(
        width: CGFloat?, _ subviews: Subviews
    ) -> (
        across: ProposedViewSize, title: CGSize, actions: CGSize
    ) {
        let title = subviews[0].sizeThatFits(.unspecified)
        let wanted = subviews[1].sizeThatFits(.unspecified)
        guard let width else { return (.unspecified, title, wanted) }
        let room = max(0, width - title.width - spacing)
        let actions =
            wanted.width > room
            ? subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil)) : wanted
        let across = ProposedViewSize(width: max(0, width - spacing - actions.width), height: nil)
        return (across, subviews[0].sizeThatFits(across), actions)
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
