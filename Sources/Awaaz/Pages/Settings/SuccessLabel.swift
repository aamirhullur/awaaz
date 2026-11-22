import SwiftUI

struct SuccessLabel: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Label(title, systemImage: Brand.Symbol.granted)
            .foregroundStyle(Brand.Color.success)
            .fixedSize()
            .transition(.granted(reduceMotion: reduceMotion))
    }
}
