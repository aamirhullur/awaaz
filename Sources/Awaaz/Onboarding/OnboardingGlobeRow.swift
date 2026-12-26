import SwiftUI

struct OnboardingGlobeRow: View {
    let model: OnboardingModel

    var body: some View {
        let _ = BenchCount.hit("OnboardingGlobeRow")
        PermissionRow(
            symbol: Brand.Symbol.onboardingGlobeRow, title: "Globe key",
            detail: "macOS opens the emoji picker when Fn is pressed alone. Set it to Do Nothing.",
            state: model.globeKeyRow)
    }
}
