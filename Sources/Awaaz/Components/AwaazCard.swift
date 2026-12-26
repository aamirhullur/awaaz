import SwiftUI

struct AwaazCard<Content: View, Accessory: View>: View {
    let heading: String?
    let note: Text?
    @ViewBuilder let content: Content
    @ViewBuilder let accessory: Accessory

    init(
        _ heading: String? = nil, note: Text? = nil, @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.heading = heading
        self.note = note
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        let _ = BenchCount.hit("AwaazCard")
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

extension AwaazCard where Accessory == EmptyView {
    init(_ heading: String? = nil, note: Text? = nil, @ViewBuilder content: () -> Content) {
        self.init(heading, note: note, content: content) { EmptyView() }
    }
}

struct AwaazCardDivider: View {
    var inset: CGFloat = Brand.Card.rowPadding

    var body: some View {
        let _ = BenchCount.hit("AwaazCardDivider")
        Rectangle()
            .fill(Brand.Color.separator)
            .frame(height: Brand.Panel.edgeWidth / 2)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

extension View {
    func awaazCardSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Card.radius, style: .continuous)
        return
            self
            .background(Brand.Color.card, in: shape)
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
    var selectableDetail = false
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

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
        let _ = BenchCount.hit("SettingRow")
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
        self.init(title, detail: Text(detail), leading: { EmptyView() }, trailing: trailing)
    }
}

extension SettingRow where Leading == EmptyView, Trailing == EmptyView {
    init(_ title: String, detail: String) {
        self.init(title, detail: Text(detail), leading: { EmptyView() }, trailing: { EmptyView() })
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
        let _ = BenchCount.hit("SettingToggle")
        SettingRow(title, detail: detail.map(Text.init)) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}

struct AwaazRowBackground: View {
    let isSelected: Bool
    let isHovered: Bool

    var body: some View {
        let _ = BenchCount.hit("AwaazRowBackground")
        Rectangle()
            .fill(isSelected ? Brand.Color.selection : isHovered ? Brand.Color.hover : .clear)
    }
}
