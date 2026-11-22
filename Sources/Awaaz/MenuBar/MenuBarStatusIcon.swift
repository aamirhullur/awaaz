import SwiftUI

// ADR 0011 D171
struct MenuBarStatusIcon: View {
    let status: AppStatus
    var flavor = AppFlavor.current

    var body: some View {
        icon
            .accessibilityLabel(status.accessibilityLabel)
    }

    @ViewBuilder private var icon: some View {
        if flavor == .dev {
            HStack(spacing: 2) {
                status.image
                Text("DEV")
            }
        } else {
            status.image
        }
    }
}
