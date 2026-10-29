import SwiftUI

/// The one dialog of the app: a title, an optional line under it, the body, and the buttons at
/// the trailing end of the footer, Cancel then the action, on the paper background. Escape
/// cancels. Return confirms when the action is the primary kind and enabled; a destructive
/// action never takes Return, so a deletion is always a click or Space on the button. The sheet
/// itself comes and goes with the system's sheet motion, which follows Reduce Motion.
struct AwaazSheet<Content: View, Leading: View>: View {
    /// The confirming action.
    struct Action {
        let title: String
        var kind: AwaazButtonStyle.Kind = .primary
        var isEnabled = true
        /// The button's accessibility identifier.
        let identifier: String
        let perform: () -> Void
    }

    let title: String
    let message: Text?
    var width: CGFloat = Brand.Sheet.width
    /// The sheet's accessibility identifier; its Cancel button is `<identifier>.cancel`.
    let identifier: String
    let action: Action
    let cancel: () -> Void
    @ViewBuilder let content: Content
    /// At the footer's leading end, such as Choose Other...
    @ViewBuilder let leading: Leading

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Sheet.gap) {
            VStack(alignment: .leading, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
                Text(title)
                    .font(Brand.Sheet.title)
                    .tracking(Brand.Sheet.titleTracking)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    message
                        .font(Brand.Sheet.message)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
            HStack(spacing: Brand.Sheet.buttonGap) {
                leading
                Spacer(minLength: Brand.Spacing.sm)
                Button("Cancel", action: cancel)
                    .buttonStyle(.awaaz)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("\(identifier).cancel")
                confirmButton
            }
        }
        .padding(Brand.Sheet.padding)
        .frame(width: width, alignment: .leading)
        .background(Brand.Color.background)
        .onExitCommand(perform: cancel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var confirmButton: some View {
        let button = Button(action.title, action: action.perform)
            .buttonStyle(AwaazButtonStyle(kind: action.kind))
            .disabled(!action.isEnabled)
            .accessibilityIdentifier(action.identifier)
        if action.kind == .primary {
            button.keyboardShortcut(.defaultAction)
        } else {
            button
        }
    }
}

extension AwaazSheet where Leading == EmptyView {
    init(
        title: String, message: Text? = nil, width: CGFloat = Brand.Sheet.width,
        identifier: String, action: Action, cancel: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title, message: message, width: width, identifier: identifier, action: action,
            cancel: cancel, content: content, leading: { EmptyView() })
    }
}

/// What a confirmation asks: the question, what happens, the destructive action's title and
/// the sheet's accessibility identifier, whose action is `<identifier>.confirm`.
struct AwaazConfirmation: Equatable {
    let title: String
    let message: String
    let confirmTitle: String
    let identifier: String
}

/// A confirmation before something is deleted: the sheet with no body, the question as its
/// title, what happens as its line, Cancel and the destructive action.
struct AwaazConfirmSheet: View {
    let confirmation: AwaazConfirmation
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AwaazSheet(
            title: confirmation.title, message: Text(confirmation.message),
            identifier: confirmation.identifier,
            action: .init(
                title: confirmation.confirmTitle, kind: .destructiveProminent,
                identifier: "\(confirmation.identifier).confirm",
                perform: {
                    dismiss()
                    confirm()
                }),
            cancel: { dismiss() }
        ) {
            EmptyView()
        }
    }
}

extension View {
    /// Presents a confirmation sheet while `isPresented` is true.
    func awaazConfirmation(
        _ confirmation: AwaazConfirmation, isPresented: Binding<Bool>,
        confirm: @escaping () -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            AwaazConfirmSheet(confirmation: confirmation, confirm: confirm)
        }
    }
}
