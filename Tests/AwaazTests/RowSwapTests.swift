import Foundation
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D342
@Suite nonisolated struct RowSwapTests {
    // ADR 0011 D343
    static let legible = 0.3

    @Test(arguments: [
        ("standard", Brand.Motion.rowSwap), ("reduced", Brand.Motion.Reduced.rowSwap),
    ])
    func oldAndNewAreNeverLegibleTogether(_ name: String, _ swap: Brand.Motion.RowSwap) {
        for step in 0...1000 {
            let elapsed = Double(step) / 1000
            let outgoing = swap.outgoingOpacity(elapsed: elapsed)
            let incoming = swap.incomingOpacity(elapsed: elapsed)
            #expect(
                outgoing <= Self.legible || incoming <= Self.legible,
                "\(name) at \(Int(elapsed * 1000)) ms: outgoing \(outgoing), incoming \(incoming)")
            if outgoing > Self.legible && incoming > Self.legible { return }
        }
        #expect(swap.outgoingOpacity(elapsed: 1) < 0.01)
        #expect(swap.incomingOpacity(elapsed: 1) > 0.99)
    }

    // ADR 0011 D344
    @Test(arguments: [
        "Awaaz/Preview/PreviewCaptionRow.swift", "Awaaz/Preview/PreviewIndicatorView.swift",
    ])
    func rowSwapsComeFromBrand(_ file: String) throws {
        let lines = try SourceScan.text(of: file).components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
        let transitions = lines.filter { $0.contains(".transition(") }
        #expect(!transitions.isEmpty, "\(file) has no row swap; update RowSwapTests")
        for line in transitions {
            #expect(
                line.contains(".transition(Brand.Motion.rowTransition("),
                "\(file): \(line) must use Brand.Motion.rowTransition")
        }
        for line in lines where line.contains("AnyTransition") || line.contains(".combined(with:") {
            Issue.record("\(file) builds its own transition: \(line)")
        }
    }
}

nonisolated extension Brand.Motion.RowSwap {
    func outgoingOpacity(elapsed: Double) -> Double {
        1 - removal.progress(elapsed: elapsed)
    }

    func incomingOpacity(elapsed: Double) -> Double {
        insertion.progress(elapsed: elapsed - insertionDelay)
    }
}

nonisolated extension Brand.Motion.RowSwap.Curve {
    func progress(elapsed: Double) -> Double {
        guard elapsed > 0 else { return 0 }
        switch self {
        case .spring(let spring):
            return spring.value(target: 1.0, time: elapsed)
        case .eased(let curve, let duration):
            return elapsed < duration ? curve.value(at: elapsed / duration) : 1
        }
    }
}
