import Testing

@Suite struct ScoringTests {
    @Test func manyFragmentsCountAsSpeakerErrors() {
        let reference = [
            Fixture.Turn(start: 0, end: 8, speaker: "first"),
            Fixture.Turn(start: 8, end: 16, speaker: "second"),
        ]
        let hypothesis = (0..<16).map { index in
            Fixture.Turn(start: Double(index), end: Double(index + 1), speaker: "voice \(index)")
        }
        #expect(Scoring.der(reference: reference, hypothesis: hypothesis) == 0.875)
    }
}
