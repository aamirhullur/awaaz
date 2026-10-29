import AppKit
import SwiftUI

/// An app's icon at 16 pt, or a plain rounded square in separator when there is none: a take's
/// detail, the Apps page's profile list and its apps table.
struct SmallAppIcon: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                    .fill(Brand.Color.separator)
            }
        }
        .frame(width: Brand.Window.appIconSize, height: Brand.Window.appIconSize)
        .accessibilityHidden(true)
    }
}
