import SwiftUI

@testable import ViewInspector

// ADR 0013 D261
extension InspectableView {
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

    // ADR 0013 D262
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
