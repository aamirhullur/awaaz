import SwiftUI

/// The one text field of the app, the mock's .field: the button's lifted fill and hairline,
/// 28 pt tall on one line, an accent ring outside the hairline while it has focus, and the
/// hairline in danger while what it holds is refused.
struct AwaazFieldModifier: ViewModifier {
    var isInvalid = false
    var multiline = false
    /// Whether the field has focus, when the caller tracks its own focus; nil and the field
    /// tracks it here.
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

/// A labelled field: its label over it in the field label type, the field at full width.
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
    /// Draws a text field as the app's one field.
    func awaazField(
        isInvalid: Bool = false, multiline: Bool = false, focused: Bool? = nil
    ) -> some View {
        modifier(AwaazFieldModifier(isInvalid: isInvalid, multiline: multiline, focused: focused))
    }
}
