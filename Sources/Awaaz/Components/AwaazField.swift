import SwiftUI

struct AwaazFieldModifier: ViewModifier {
    let isInvalid: Bool
    let focused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Field.radius, style: .continuous)
        content
            .textFieldStyle(.plain)
            .font(Brand.Font.settingsBody)
            .foregroundStyle(Brand.Color.textPrimary)
            .padding(.horizontal, Brand.Field.padding)
            .frame(minHeight: Brand.Field.height)
            .background(Brand.Color.control, in: shape)
            .overlay {
                shape.strokeBorder(
                    isInvalid ? Brand.Color.danger : Brand.Color.hairline,
                    lineWidth: Brand.Panel.edgeWidth)
            }
            .overlay {
                if focused {
                    shape
                        .inset(by: -Brand.Field.focusRing / 2)
                        .stroke(
                            Color.accentColor.opacity(Brand.Field.focusRingOpacity),
                            lineWidth: Brand.Field.focusRing)
                }
            }
    }
}

struct AwaazLabeledField<Field: View>: View {
    let label: String
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Text(label)
                .font(Brand.Field.label)
                .foregroundStyle(Brand.Color.textSecondary)
                .accessibilityHidden(true)
            field
        }
    }
}

extension View {
    func awaazField(isInvalid: Bool = false, focused: Bool) -> some View {
        modifier(AwaazFieldModifier(isInvalid: isInvalid, focused: focused))
    }
}
