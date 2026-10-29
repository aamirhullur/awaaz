import SwiftUI

/// The Globe key row: what macOS does with a bare Fn press, and the live status that turns to
/// Set to Do Nothing the moment the setting changes.
struct OnboardingGlobeRow: View {
    let model: OnboardingModel

    var body: some View {
        PermissionRow(
            symbol: Brand.Symbol.onboardingGlobeRow, title: "Globe key",
            detail: "macOS opens the emoji picker when Fn is pressed alone. Set it to Do Nothing.",
            state: model.globeKeyRow)
    }
}
