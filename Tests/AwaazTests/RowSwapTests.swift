import Foundation
import Testing

@testable import Awaaz

/// The caption row's swap must never show two captions legibly at once: a symmetric crossfade
/// drew "Copied." over "Writing" for about 100 ms in a 60 fps recording (2026-11-12).
@Suite nonisolated struct RowSwapTests {
    /// Above this opacity a caption reads as a word.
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

    /// Every swap in the caption row and its indicator comes from Brand.Motion.rowSwap, so no
    /// file builds its own crossfade that lets old and new overlap.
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
