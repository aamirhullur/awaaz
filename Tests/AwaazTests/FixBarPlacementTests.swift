import CoreGraphics
import Testing

@testable import Awaaz

@Suite struct FixBarPlacementTests {
    /// A pane 400 pt wide showing the text from y 0, the text's lines 22 pt tall.
    static let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    static let size = CGSize(width: 60, height: 34)

    static func place(_ selection: CGRect, bounds: CGRect = bounds) -> FixBarPlacement {
        FixBarPlacement(
            selection: selection, size: size, bounds: bounds, gap: 2, margin: 8, arrowInset: 20)
    }

    @Test func itSitsJustAboveTheSelectionCentredOnIt() {
        let placement = Self.place(CGRect(x: 150, y: 88, width: 60, height: 22))
        #expect(placement.edge == .above)
        #expect(placement.frame == CGRect(x: 150, y: 52, width: 60, height: 34))
        #expect(placement.arrowX == 30)
    }

    @Test func itNeverCoversTheSelectedWords() {
        let selection = CGRect(x: 100, y: 44, width: 80, height: 22)
        let placement = Self.place(selection)
        #expect(!placement.frame.intersects(selection))
        #expect(placement.frame.maxY == selection.minY - 2)
    }

    @Test func tooCloseToTheTopItGoesBelowWithTheArrowUp() {
        let selection = CGRect(x: 150, y: 20, width: 60, height: 22)
        let placement = Self.place(selection)
        #expect(placement.edge == .below)
        #expect(placement.frame.minY == selection.maxY + 2)
        #expect(!placement.frame.intersects(selection))
    }

    @Test func theTopIsThePanesNotTheTexts() {
        let bounds = CGRect(x: 0, y: -40, width: 400, height: 300)
        let placement = Self.place(CGRect(x: 150, y: 0, width: 60, height: 22), bounds: bounds)
        #expect(placement.edge == .above)
        #expect(placement.frame.minY == -36)
    }

    @Test func nearTheLeadingSideItStaysInsideWithTheArrowOnTheWords() {
        let placement = Self.place(CGRect(x: 0, y: 88, width: 30, height: 22))
        #expect(placement.frame.minX == 8)
        #expect(placement.arrowX == 20)
    }

    @Test func nearTheTrailingSideItStaysInsideWithTheArrowOnTheWords() {
        let placement = Self.place(CGRect(x: 356, y: 88, width: 20, height: 22))
        #expect(placement.frame.maxX == 392)
        #expect(placement.arrowX == 34)
    }

    @Test func theArrowNeverLeavesTheStraightPartOfThePill() {
        let placement = Self.place(CGRect(x: 396, y: 88, width: 4, height: 22))
        #expect(placement.arrowX == 40)
    }

    @Test func aPaneNarrowerThanTheBarKeepsItsLeadingEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 50, height: 300)
        let placement = Self.place(CGRect(x: 10, y: 88, width: 20, height: 22), bounds: bounds)
        #expect(placement.frame.minX == 8)
    }
}
