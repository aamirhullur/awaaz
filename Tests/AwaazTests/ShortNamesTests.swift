import Testing

@testable import Awaaz

// ADR 0011 D397
@Suite struct ShortNamesTests {
    @Test func eachPersonIsTheirFirstNameUnlessAnotherShares() {
        let names = ShortNames([
            "Tamsin Rook", "Odile Fenwick", "Odile Marsh", "Bram Kessler", "Bram Kline", "Bram",
            "Zo\u{EB} \u{C5}ngstr\u{F6}m",
        ])
        #expect(names["Tamsin Rook"] == "Tamsin")
        #expect(names["Odile Fenwick"] == "Odile F.")
        #expect(names["Odile Marsh"] == "Odile M.")
        #expect(names["Bram Kessler"] == "Bram Kessler", "the same initial is no help")
        #expect(names["Bram Kline"] == "Bram Kline")
        #expect(names["Bram"] == "Bram")
        #expect(names["Zo\u{EB} \u{C5}ngstr\u{F6}m"] == "Zo\u{EB}")
        #expect(names["Someone Unknown"] == "Someone Unknown")
    }
}
