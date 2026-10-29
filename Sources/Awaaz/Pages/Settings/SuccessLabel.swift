import SwiftUI

/// A done state at the trailing end of a row: a filled checkmark and a word, in success. It
/// arrives the way a permission row's Granted does.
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
