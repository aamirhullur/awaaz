import SwiftUI

struct TakeAppIcon: View {
    let bundleID: String?

    var body: some View {
        SmallAppIcon(image: AppIconLookup.icon(for: bundleID))
    }
}
