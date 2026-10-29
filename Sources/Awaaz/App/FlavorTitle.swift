import SwiftUI

extension EnvironmentValues {
    /// The flavor a view draws for: `AppFlavor.shown`, or the one an offscreen test sets.
    @Entry var appFlavor: AppFlavor = .shown
}

extension View {
    /// Titles the window `title`, with the app's name after it in Awaaz Dev; as
    /// `navigationTitle`, it names the window in Mission Control and the Window menu.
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
