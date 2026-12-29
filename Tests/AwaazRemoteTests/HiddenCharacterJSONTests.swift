import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand

@Suite struct HiddenCharacterJSONTests {
    // ADR 0015 D17
    @Test(
        "a title with a hidden character above U+FFFF prints as JSON and reads back whole",
        arguments: [
            "Rugby \u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F} squad",
            "Rugby \u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F} squad",
            "Rugby \u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F} squad",
            "Number \u{110BD} sign",
        ])
    func aHiddenCharacterAboveTheBasicPlaneIsASurrogatePair(title: String) throws {
        let meeting = MeetingInfo(
            id: UUID(), started: Date(timeIntervalSince1970: 1_791_000_000), ended: nil,
            title: title, app: "Parley", minutes: 1, state: .ready, lineCount: 0, people: [])
        let printed = Answer.jsonLine(Answer.json([meeting]))
        let shown = String(decoding: printed, as: UTF8.self)
        #expect(!shown.unicodeScalars.dropLast().contains(where: Printable.hides))
        let list = try #require(
            try JSONSerialization.jsonObject(with: Data(printed)) as? [[String: Any]])
        #expect(list.first?["title"] as? String == title)
    }

    @Test func aTagCharacterIsWrittenAsItsTwoCodeUnits() {
        #expect(Answer.escaped("a\u{E0067}b") == "a\\uDB40\\uDC67b")
        #expect(Answer.escaped("a\u{7F}b\u{202E}") == "a\\u007Fb\\u202E")
    }
}
