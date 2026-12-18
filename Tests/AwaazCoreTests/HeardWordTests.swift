import Testing

@testable import AwaazCore

// ADR 0002 D192
@Suite struct HeardWordTests {
    static func word(_ text: String, at start: Double) -> HeardWord {
        HeardWord(text: text, start: start, end: start + 0.3, confidence: 0.9)
    }

    @Test func wordsTakeTheTextsCaseAndPunctuation() throws {
        let heard = [
            Self.word("plim,", at: 0.1), Self.word("the", at: 0.5), Self.word("vorrel", at: 0.9),
        ]
        let aligned = try #require(HeardWord.aligned(heard, to: "Plim the vorrel."))
        #expect(aligned.map(\.text) == ["Plim", "the", "vorrel."])
        #expect(aligned.map(\.start) == [0.1, 0.5, 0.9])
    }

    @Test func aWordWithASpaceInsideTakesAsManyPartsOfTheText() throws {
        let heard = [Self.word("grask .", at: 0.1), Self.word("Twice", at: 0.5)]
        let aligned = try #require(HeardWord.aligned(heard, to: "grask . Twice"))
        #expect(aligned.map(\.text) == ["grask .", "Twice"])
    }

    @Test(arguments: [
        "plim the vorrel and more", "plim the", "plim a vorrel", "", "   ",
    ])
    func otherWordsAlignToNothing(text: String) {
        let heard = [
            Self.word("plim", at: 0.1), Self.word("the", at: 0.5), Self.word("vorrel", at: 0.9),
        ]
        #expect(HeardWord.aligned(heard, to: text) == nil)
    }

    @Test(arguments: [
        "plim  the vorrel", " plim the vorrel", "plim the vorrel ", "plim\nthe vorrel",
    ])
    func wordsThatDoNotJoinIntoTheTextAlignToNothing(text: String) {
        let heard = [
            Self.word("plim", at: 0.1), Self.word("the", at: 0.5), Self.word("vorrel", at: 0.9),
        ]
        #expect(HeardWord.aligned(heard, to: text) == nil)
    }

    @Test func noWordsAlignToNothing() {
        #expect(HeardWord.aligned([], to: "plim") == nil)
    }
}
