import SwiftUI

@testable import ViewInspector

/// What ViewInspector does not read on its own: the keyboard shortcut a view carries. SwiftUI
/// writes it as an environment value on the button, which ViewInspector keeps with the view's
/// other modifiers.
extension InspectableView {
    /// The keyboard shortcut set on this view, or nil for none.
    func keyboardShortcut() -> KeyboardShortcut? {
        for modified in content.medium.viewModifiers {
            guard let modifier = Mirror(reflecting: modified).descendant("modifier"),
                String(describing: type(of: modifier)).contains("KeyboardShortcut"),
                let value = Mirror(reflecting: modifier).descendant("value"),
                let shortcut = value as? KeyboardShortcut?
            else { continue }
            return shortcut
        }
        return nil
    }

    /// Whether this view or any under it carries `.searchable`, the window toolbar's search
    /// field: SwiftUI's SearchModifier, which ViewInspector keeps with the view's other
    /// modifiers.
    func hasSearchable() -> Bool {
        let carries = { (modifiers: [Any]) in
            modifiers.contains { modified in
                guard let modifier = Mirror(reflecting: modified).descendant("modifier") else {
                    return false
                }
                return String(describing: type(of: modifier)).hasPrefix("SearchModifier")
            }
        }
        return carries(content.medium.viewModifiers)
            || !findAll(where: { carries($0.content.medium.viewModifiers) }).isEmpty
    }
}

/// Waits for `condition`, turning the main actor between looks, for work a tapped button
/// started in a task; false if it never holds within `limit`.
@MainActor
func eventually(
    within limit: Duration = .seconds(2), _ condition: () -> Bool
) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + limit
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
