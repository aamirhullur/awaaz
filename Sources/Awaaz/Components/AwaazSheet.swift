import SwiftUI

// ADR 0011 D106
struct AwaazSheet<Content: View, Leading: View>: View {
    struct Action {
        let title: String
        var kind: AwaazButtonStyle.Kind = .primary
        var isEnabled = true
        let identifier: String
        let perform: () -> Void
    }

    let title: String
    let message: Text?
    var width: CGFloat = Brand.Sheet.width
    let identifier: String
    let action: Action
    let cancel: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let leading: Leading

    var body: some View {
        let _ = BenchCount.hit("AwaazSheet")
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

struct AwaazConfirmation: Equatable {
    let title: String
    let message: String
    let confirmTitle: String
    let identifier: String
}

struct AwaazConfirmSheet: View {
    let confirmation: AwaazConfirmation
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let _ = BenchCount.hit("AwaazConfirmSheet")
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
    func awaazConfirmation(
        _ confirmation: AwaazConfirmation, isPresented: Binding<Bool>,
        confirm: @escaping () -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            AwaazConfirmSheet(confirmation: confirmation, confirm: confirm)
        }
    }

    // ADR 0011 D196
    func awaazConfirmation<Item: Identifiable>(
        item: Binding<Item?>, confirmation: @escaping (Item) -> AwaazConfirmation,
        confirm: @escaping (Item) -> Void
    ) -> some View {
        sheet(item: item) { item in
            AwaazConfirmSheet(confirmation: confirmation(item)) { confirm(item) }
        }
    }
}
