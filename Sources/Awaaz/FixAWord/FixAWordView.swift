import SwiftUI

/// The Always write as popover: the heard words, a field prefilled with them and focused, then
/// Once and Always. Return presses Always; Escape closes without a change.
struct FixAWordView: View {
    @State var fix: FixAWord
    /// Called with the fix and whether it is Always, or with nil to close without a change.
    let finish: (FixAWord?, _ always: Bool) -> Void
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            row("Heard") {
                DictionaryMark(text: fix.heard, side: .heard)
                    .accessibilityLabel(fix.heard)
            }
            row("Write as") {
                TextField("Write as", text: $fix.written)
                    .labelsHidden()
                    .focused($isFieldFocused)
                    .awaazField(focused: isFieldFocused)
                    .accessibilityIdentifier("takes.fix.writeAs")
            }
            HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
                Spacer()
                Button("Once") { finish(fix, false) }
                    .buttonStyle(AwaazButtonStyle(size: .small))
                    .disabled(!fix.canAlways)
                    .accessibilityIdentifier("takes.fix.once")
                Button("Always") { finish(fix, true) }
                    .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!fix.canAlways)
                    .accessibilityIdentifier("takes.fix.always")
            }
            .padding(.top, Brand.Spacing.xs)
        }
        .font(Brand.Font.fixPopover)
        .controlSize(.small)
        .padding(.vertical, Brand.Spacing.md)
        .padding(.horizontal, Brand.Spacing.md + Brand.Spacing.xxs)
        .frame(width: Brand.Window.fixPopoverWidth)
        .onAppear { isFieldFocused = true }
        .onExitCommand { finish(nil, false) }
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: Brand.Spacing.sm) {
            Text(label)
                .foregroundStyle(Brand.Color.textTertiary)
                .frame(width: Brand.Window.fixLabelWidth, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
