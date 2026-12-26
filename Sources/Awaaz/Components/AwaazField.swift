import SwiftUI

struct AwaazFieldModifier: ViewModifier {
    var isInvalid = false
    var multiline = false
    var focused: Bool?
    @FocusState private var ownFocus: Bool

    private var isFocused: Bool {
        focused ?? ownFocus
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Field.radius, style: .continuous)
        tracked(content)
            .textFieldStyle(.plain)
            .font(Brand.Font.settingsBody)
            .foregroundStyle(Brand.Color.textPrimary)
            .padding(.horizontal, Brand.Field.padding)
            .padding(.vertical, multiline ? Brand.Field.verticalPadding : 0)
            .frame(minHeight: Brand.Field.height)
            .background(Brand.Color.control, in: shape)
            .overlay {
                shape.strokeBorder(
                    isInvalid ? Brand.Color.danger : Brand.Color.hairline,
                    lineWidth: Brand.Panel.edgeWidth)
            }
            .overlay {
                if isFocused {
                    shape
                        .inset(by: -Brand.Field.focusRing / 2)
                        .stroke(
                            Color.accentColor.opacity(Brand.Field.focusRingOpacity),
                            lineWidth: Brand.Field.focusRing)
                }
            }
    }

    @ViewBuilder private func tracked(_ content: Content) -> some View {
        if focused == nil {
            content.focused($ownFocus)
        } else {
            content
        }
    }
}

struct AwaazLabeledField<Field: View>: View {
    let label: String
    @ViewBuilder let field: Field

    var body: some View {
        let _ = BenchCount.hit("AwaazLabeledField")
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
    func awaazField(
        isInvalid: Bool = false, multiline: Bool = false, focused: Bool? = nil
    ) -> some View {
        modifier(AwaazFieldModifier(isInvalid: isInvalid, multiline: multiline, focused: focused))
    }
}
