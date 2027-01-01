import SwiftUI

struct AwaazCard<Content: View, Accessory: View>: View {
    let heading: String?
    let note: Text?
    let content: Content
    let accessory: Accessory

    init(
        _ heading: String? = nil, note: Text? = nil, @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.heading = heading
        self.note = note
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Window.cardHeadingGap) {
            if let heading {
                HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                    Text(heading)
                        .font(Brand.Card.heading)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    accessory
                }
                .padding(.leading, Brand.Spacing.xxs)
            }
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .awaazCardSurface()
            if let note {
                note
                    .font(Brand.Card.note)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Brand.Spacing.xxs)
                    .padding(.top, Brand.Spacing.xxs)
            }
        }
    }
}

struct AwaazCardDivider: View {
    @Environment(\.displayScale) private var displayScale
    var inset: CGFloat = Brand.Card.rowPadding

    var body: some View {
        Rectangle()
            .fill(Brand.Color.separator)
            .frame(height: max(Brand.Panel.edgeWidth / 2, 1 / displayScale))
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

extension View {
    func outlined(
        _ fill: Color, edge: Color, width: CGFloat = Brand.Panel.edgeWidth,
        in shape: some InsettableShape
    ) -> some View {
        background(fill, in: shape)
            .overlay { shape.strokeBorder(edge, lineWidth: width) }
    }

    func panelShadow(dark: Bool) -> some View {
        shadow(
            color: .black.opacity(Brand.Panel.contactShadowOpacity(dark: dark)),
            radius: Brand.Panel.contactShadowRadius, y: Brand.Panel.contactShadowOffset
        )
        .shadow(
            color: .black.opacity(Brand.Panel.shadowOpacity(dark: dark)),
            radius: Brand.Panel.shadowRadius, y: Brand.Panel.shadowOffset)
    }

    func awaazCardSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Card.radius, style: .continuous)
        return background(Brand.Color.card, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
            }
    }
}

// ADR 0011 D104
struct SettingRow<Leading: View, Trailing: View>: View {
    let title: String
    let detail: Text?
    let selectableDetail: Bool
    let leading: Leading
    let trailing: Trailing

    init(
        _ title: String, detail: Text? = nil, selectableDetail: Bool = false,
        @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.detail = detail
        self.selectableDetail = selectableDetail
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Brand.Spacing.md) {
            leading
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(title)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                if let detail {
                    let styled =
                        detail
                        .font(Brand.Card.rowDetail)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if selectableDetail {
                        styled.textSelection(.enabled)
                    } else {
                        styled
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Card.rowVerticalPadding)
        .frame(minHeight: Brand.Card.rowMinHeight)
        .accessibilityElement(children: .contain)
    }
}

extension SettingRow where Leading == EmptyView {
    init(_ title: String, detail: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, detail: detail, leading: { EmptyView() }, trailing: trailing)
    }

    init(_ title: String, detail: String, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, detail: Text(detail), trailing: trailing)
    }
}

struct SettingToggle: View {
    let title: String
    let detail: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingRow(title, detail: detail.map(Text.init)) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}
