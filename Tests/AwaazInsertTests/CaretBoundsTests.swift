import CoreGraphics
import Testing

@testable import AwaazInsert

// ADR 0005 D259
@Suite struct CaretBoundsTests {
    static let marked = CGRect(x: 40, y: 60, width: 2, height: 18)
    static let ranged = CGRect(x: 41, y: 61, width: 0, height: 13)
    static let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func located(
        empty: Bool = true, marker: AccessibilityFocusReader.MarkerBounds,
        offset: CGRect? = CaretBoundsTests.ranged
    ) -> (bounds: CGRect?, asked: [String]) {
        var asked: [String] = []
        let bounds = AccessibilityFocusReader.caretBounds(
            isSelectionEmpty: empty,
            byMarker: {
                asked.append("marker")
                return marker
            },
            byOffset: {
                asked.append("offset")
                return offset
            },
            isOnScreen: Self.screen.contains)
        return (bounds, asked)
    }

    @Test func aMarkersCaretNeedsNoRequestByOffset() {
        let answer = located(marker: .found(Self.marked))
        #expect(answer.bounds == Self.marked)
        #expect(answer.asked == ["marker"])
    }

    @Test func aSelectionIsLocatedByOffsetAlone() {
        let answer = located(empty: false, marker: .found(Self.marked))
        #expect(answer.bounds == Self.ranged)
        #expect(answer.asked == ["offset"])
    }

    @Test(arguments: [
        AccessibilityFocusReader.MarkerBounds.nothing, .found(.zero), .found(.null),
        .found(.infinite), .found(CGRect(x: 40, y: 60, width: 2, height: 0)),
        .found(CGRect(x: 40, y: 60, width: 0, height: 18)),
        .found(CGRect(x: 40, y: 60, width: 600, height: 300)),
        .found(CGRect(x: 40, y: 2000, width: 2, height: 18)),
        .found(CGRect(x: -300, y: 60, width: 2, height: 18)),
    ])
    func anUnusableMarkerAnswerFallsBackToTheOffset(
        marker: AccessibilityFocusReader.MarkerBounds
    ) {
        #expect(located(marker: marker).bounds == Self.ranged)
        #expect(located(marker: marker, offset: nil).bounds == nil)
        #expect(located(marker: marker).asked == ["marker", "offset"])
    }

    @Test func anAppThatDoesNotAnswerIsNotAskedTwice() {
        let answer = located(marker: .noAnswer)
        #expect(answer.bounds == nil)
        #expect(answer.asked == ["marker"])
    }
}
