import SwiftUI
import Synchronization

// ADR 0011 D430
nonisolated final class PreviewLineCheck: Sendable {
    private let differs = Atomic(false)

    var hasDiffered: Bool {
        differs.load(ordering: .relaxed)
    }

    func compare(_ layout: Text.Layout, with starts: [Int]) {
        guard !starts.isEmpty else { return }
        let drawn = layout.map { line in line.flatMap(\.characterIndices).min() }
        guard let first = drawn.first ?? nil else { return }
        let matches =
            drawn.count == starts.count
            && zip(drawn, starts).allSatisfy { line, start in
                line.map { first.distance(to: $0) == start } ?? true
            }
        if !matches {
            differs.store(true, ordering: .relaxed)
        }
    }
}
