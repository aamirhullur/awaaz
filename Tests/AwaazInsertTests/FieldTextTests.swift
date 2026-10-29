import Testing

@testable import AwaazInsert

@Suite struct FieldTextTests {
    @Test func normalisingFoldsChromiumAndTypographicStandIns() {
        #expect(
            FieldText.normalized("a\u{00A0}b\u{202F}c \u{2014} \u{2018}x\u{2019} \u{201C}y\u{201D}")
                == "a b c - 'x' \"y\"")
        #expect(FieldText.normalized("wait\u{2026}") == "wait...")
        #expect(FieldText.normalized("one\ntwo") == "one\ntwo")
        #expect(FieldText.normalized("ask \u{FFFC} now") == "ask \u{FFFC} now")
    }

    @Test(
        "the paste is found within two units of the anchor, whitespace aside",
        arguments: [
            // Exactly where the anchor says.
            ("Hi. Hello there.", "Hello there.", 16, 4..<16 as Range<Int>?),
            // A smart space the app added before the paste moves its end by one.
            ("Hi.  Hello there.", "Hello there.", 16, 5..<17),
            // Chromium's no-break spaces and curly quotes.
            ("Hi. Hello\u{00A0}there\u{2019}s.", "Hello there's.", 18, 4..<18),
            // An en dash for a hyphen, an ellipsis for three periods.
            ("x well\u{2013}known\u{2026}", "well-known...", 13, 2..<13),
            // An emoji Chromium reports as an object replacement character.
            ("ok \u{FFFC} done", "\u{1F600} done", 10, 3..<9),
            // The text elsewhere does not count.
            ("Hello there. Hi. ", "Hello there.", 17, nil),
            ("Hi. Hello there.", "Hello there.", 19, nil),
            // Edited already, or nothing to find.
            ("Hi. Hello thare.", "Hello there.", 16, nil),
            ("Hi.", "", 3, nil),
            // Offsets are UTF-16 units.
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
        // Ending at 3 and at 5, each one unit from the anchor: nothing is proven.
        #expect(FieldText.locate("a a", in: "a a a", near: [4]) == nil)
    }
}
