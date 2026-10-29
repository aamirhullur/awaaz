import AwaazParakeet
import Testing

@Suite struct UnifiedLatencyTests {
    @Test func theDefaultLooksAheadEnoughToHearAPhraseAfterAPause() {
        #expect(UnifiedLatency.standard == .seconds1)
        #expect(UnifiedLatency.standard.rawValue == "70_7_7")
    }
}
