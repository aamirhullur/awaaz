import SwiftUI

extension EnvironmentValues {
    @Entry var appFlavor: AppFlavor = .shown
}

extension View {
    // ADR 0010 D30
    func flavorTitle(_ title: String) -> some View {
        modifier(FlavorTitle(title: title))
    }
}

private struct FlavorTitle: ViewModifier {
    let title: String
    @Environment(\.appFlavor) private var flavor

    func body(content: Content) -> some View {
        content.navigationTitle(flavor.windowTitle(title))
    }
}
