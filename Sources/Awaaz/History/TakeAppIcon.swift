import SwiftUI

/// The icon of the app a take went to; the plain square when the app is not on this Mac or the
/// take could not tell.
struct TakeAppIcon: View {
    let bundleID: String?

    var body: some View {
        SmallAppIcon(image: AppIconLookup.icon(for: bundleID))
    }
}
