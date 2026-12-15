import SwiftUI

struct TakeAppIcon: View {
    let bundleID: String?
    @Environment(\.appIcons) private var icons

    var body: some View {
        SmallAppIcon(image: icons.icon(for: bundleID))
    }
}
