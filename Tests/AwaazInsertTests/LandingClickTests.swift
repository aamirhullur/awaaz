import ApplicationServices
import Testing

@testable import AwaazInsert

// ADR 0005 D125
@Suite struct LandingClickTests {
    private let field = AXUIElementCreateApplication(Int32.max)
    private let other = AXUIElementCreateApplication(Int32.max - 1)
    private let frame = CGRect(x: 10, y: 10, width: 200, height: 80)

    @Test func aClickInsideTheFieldCountsWhateverElementItHits() {
        #expect(
            AccessibilityLandingFinder.click(
                at: CGPoint(x: 20, y: 70), hit: other, isOn: field, frame: frame))
    }

    @Test func aClickOnTheFieldCountsWithoutAFrame() {
        #expect(
            AccessibilityLandingFinder.click(at: .zero, hit: field, isOn: field, frame: nil))
    }

    @Test func aClickElsewhereDoesNotCount() {
        #expect(
            !AccessibilityLandingFinder.click(
                at: CGPoint(x: 20, y: 95), hit: other, isOn: field, frame: frame))
    }
}
