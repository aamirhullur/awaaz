import AppKit
import SwiftUI

struct SmallAppIcon: View {
    let image: NSImage?

    var body: some View {
        let _ = BenchCount.hit("SmallAppIcon")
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
