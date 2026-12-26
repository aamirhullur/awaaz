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
        if !matches, !hasDiffered {
            let zero = layout.first?.first?.characterIndices.first
            let seen = layout.map { line in
                line.map { run in
                    let at = run.characterIndices.map { zero!.distance(to: $0) }
                    return
                        "w\(run[PreviewWordIndex.self]?.index ?? -1):\(at.min() ?? -1)-\(at.max() ?? -1)"
                }.joined(separator: " ")
            }
            print(
                "DIFF lines \(drawn.count) tops \(layout.map { $0.typographicBounds.rect.minY }) expected \(starts)\n"
                    + seen.map { "DIFF  [\($0)]" }.joined(separator: "\n"))
        }
        if !matches {
            differs.store(true, ordering: .relaxed)
        }
    }
}
