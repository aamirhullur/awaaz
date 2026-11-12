import SwiftUI

/// The bounds of the named elements a view draws, for the layout tests that fail when two of them
/// touch or one crowds its card's edge. A preference nothing in the app reads, so the app pays
/// no layout pass, state or timer for it.
nonisolated struct LayoutProbe: PreferenceKey {
    /// One drawn element: its name and its bounds, resolved by whoever reads the preference.
    struct Mark {
        let name: String
        let bounds: Anchor<CGRect>
    }

    static let defaultValue: [Mark] = []

    static func reduce(value: inout [Mark], nextValue: () -> [Mark]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Names this view's bounds for the layout tests; `drawn` false leaves out a view that is
    /// laid out but not shown, such as a hint at zero opacity.
    func layoutProbe(_ name: String, drawn: Bool = true) -> some View {
        // Transform, not set: a plain anchor preference would drop the marks of the views inside.
        transformAnchorPreference(key: LayoutProbe.self, value: .bounds) { marks, bounds in
            if drawn {
                marks.append(LayoutProbe.Mark(name: name, bounds: bounds))
            }
        }
    }
}
