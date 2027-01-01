import Testing

@testable import AwaazInsert

@Suite struct FieldTextTests {
    func folded(_ text: String) -> String {
        String(FieldText.marks(text).map(\.character))
    }

    @Test func normalisingFoldsChromiumAndTypographicStandIns() {
        #expect(
            folded("a\u{00A0}b\u{202F}c \u{2014} \u{2018}x\u{2019} \u{201C}y\u{201D}")
                == "abc-'x'\"y\"")
        #expect(folded("wait\u{2026}") == "wait...")
        #expect(folded("one\ntwo") == "onetwo")
        #expect(folded("ask \u{FFFC} now") == "ask\u{FFFC}now")
    }

    @Test(
        "the paste is found within two units of the anchor, whitespace aside",
        arguments: [
            ("Hi. Hello there.", "Hello there.", 16, 4..<16 as Range<Int>?),
            // ADR 0005 D169
            ("Hi.  Hello there.", "Hello there.", 16, 5..<17),
            // ADR 0005 D170
            ("Hi. Hello\u{00A0}there\u{2019}s.", "Hello there's.", 18, 4..<18),
            // ADR 0005 D171
            ("x well\u{2013}known\u{2026}", "well-known...", 13, 2..<13),
            // ADR 0005 D172
            ("ok \u{FFFC} done", "\u{1F600} done", 10, 3..<9),
            ("Hello there. Hi. ", "Hello there.", 17, nil),
            ("Hi. Hello there.", "Hello there.", 19, nil),
            ("Hi. Hello thare.", "Hello there.", 16, nil),
            ("Hi.", "", 3, nil),
            ("\u{1F600} ok", "ok", 4, 3..<5),
        ])
    func locates(value: String, pasted: String, anchor: Int, expected: Range<Int>?) {
        #expect(FieldText.locate(pasted, in: value, near: [anchor]) == expected)
    }

    @Test func leadingAndTrailingWhitespaceIsPartOfTheRangeWhereTheFieldHasIt() {
        #expect(FieldText.locate(" next bit ", in: "First. next bit ", near: [16]) == 6..<16)
        #expect(FieldText.locate(" next bit", in: "First.next bit", near: [14]) == 6..<14)
    }

    @Test func eitherAnchorWillDo() {
        #expect(FieldText.locate("there", in: "Hi there", near: [40, 8]) == 3..<8)
        #expect(FieldText.locate("there", in: "Hi there", near: []) == nil)
    }

    @Test func twoEquallyGoodPlacesAreNoPlace() {
        #expect(FieldText.locate("a a", in: "a a a", near: [4]) == nil)
    }
}
