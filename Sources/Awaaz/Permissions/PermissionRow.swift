import SwiftUI

/// One permission: its symbol, what it is for, and the button or checkmark that goes with it.
struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let state: PermissionRowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Brand.Spacing.md) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: Brand.Window.permissionSymbolSize))
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(width: Brand.Spacing.xl)
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(title)
                    .font(Brand.Font.settingsEmphasis)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(detail)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Brand.Spacing.sm)
            trailing
        }
        .padding(.horizontal, Brand.Spacing.md)
        .padding(.vertical, Brand.Spacing.sm)
        .frame(minHeight: Brand.Window.permissionRowHeight)
        .modifier(GrantedMotion(state: state))
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .checking:
            ProgressView().controlSize(.small)
        case .granted(let label):
            HStack(spacing: Brand.Spacing.xs) {
                Image(systemName: Brand.Symbol.granted)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Brand.Color.onAccent, Brand.Color.success)
                    .font(.system(size: Brand.Panel.indicatorSymbolSize))
                Text(label)
                    .font(Brand.Font.historyMeta.weight(.medium))
                    .foregroundStyle(Brand.Color.success)
            }
            .transition(.granted(reduceMotion: reduceMotion))
        case .action(let label, let prominent, let action):
            if prominent {
                Button(label, action: action)
                    .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
            } else {
                Button(label, action: action)
                    .buttonStyle(.awaazSmall)
            }
        case .downloading:
            HStack(spacing: Brand.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Downloading")
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
        case .progress(let fraction):
            DownloadProgress(fraction: fraction)
        case .preparing:
            HStack(spacing: Brand.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Preparing")
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
        case .unavailable(let reason):
            Text(reason)
                .font(Brand.Font.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
    }
}

/// The Granted check's motion, shared by the permission rows and the Globe key status in
/// Settings: the check arrives on permissionGranted, but only once the row has shown what came
/// before it, so a check already in place as the window appears does not animate in.
struct GrantedMotion: ViewModifier {
    let isGranted: Bool
    let isPending: Bool
    @State private var hasBeenPending = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: PermissionRowState) {
        isGranted = state.isGranted
        isPending = state.isPending
    }

    func body(content: Content) -> some View {
        content
            .animation(
                hasBeenPending
                    ? Brand.Motion.animation(
                        Brand.Motion.permissionGranted, Brand.Motion.Reduced.permissionGranted,
                        reduceMotion: reduceMotion)
                    : nil,
                value: isGranted
            )
            .onChange(of: isPending, initial: true) { _, pending in
                if pending {
                    hasBeenPending = true
                }
            }
    }
}

extension AnyTransition {
    /// The Granted check arriving: from 0.9 at its trailing edge, where the button stood, as it
    /// fades in; a fade alone under Reduce motion.
    static func granted(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .trailing).combined(with: .opacity)
    }
}
