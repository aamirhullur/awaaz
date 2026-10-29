import SwiftUI

/// The menu bar icon for one status, with DEV beside it in Awaaz Dev so the two icons are never
/// confused. Apart from the label so the offscreen tests draw every status without the label's
/// launch work.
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
