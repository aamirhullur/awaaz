import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D159
@Suite struct NumberSpellerTests {
    @Test func aTextFullOfNumbersBuildsOneFormatter() {
        var built = 0
        var speller = NumberSpeller {
            built += 1
            return NumberSpeller.english()
        }
        #expect(speller.spoken("orchard") == "orchard")
        #expect(built == 0)
        for number in 0..<200 { _ = speller.spoken("\(number)trox") }
        #expect(built == 1)
    }

    @Test func aNumberReadsTheSameWhateverWasReadBefore() {
        var speller = NumberSpeller()
        let odd = [
            "5trox", "q7", "007", "0", "1250", "2nd", "3x4y5", "9223372036854775807",
            "9223372036854775808", "\u{0665}", "caf\u{E9}12", "", "x",
        ]
        for letters in odd + (0..<150).map({ String($0 * $0 * 7_919) }) + odd {
            var fresh = NumberSpeller()
            #expect(speller.spoken(letters) == fresh.spoken(letters), "read: \(letters)")
        }
        #expect(speller.spoken("5trox") == "fivetrox")
        #expect(speller.spoken("1250") == "onethousandtwohundredfifty")
        #expect(speller.spoken("9223372036854775808") == "9223372036854775808")
    }
}
