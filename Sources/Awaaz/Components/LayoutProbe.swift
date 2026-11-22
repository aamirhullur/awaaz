import SwiftUI

// ADR 0013 D25
nonisolated struct LayoutProbe: PreferenceKey {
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
    func layoutProbe(_ name: String, drawn: Bool = true) -> some View {
        // ADR 0013 D26
        transformAnchorPreference(key: LayoutProbe.self, value: .bounds) { marks, bounds in
            if drawn {
                marks.append(LayoutProbe.Mark(name: name, bounds: bounds))
            }
        }
    }
}
