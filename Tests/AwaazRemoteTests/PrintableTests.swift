import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand

@Suite struct PrintableTests {
    @Test func aTerminalNeverGetsAControlSequenceFromMeetingText() {
        let text = "# Call\u{1B}]0;owned\u{07}\n\n**Eve\u{9B}31m** (0:01): hi\u{202E}there\tok\r\n"
        #expect(
            Printable.cleaned(text, keepingLines: true)
                == "# Call\u{FFFD}]0;owned\u{FFFD}\n\n**Eve\u{FFFD}31m** (0:01): hi\u{FFFD}there\tok\u{FFFD}\n"
        )
        #expect(Printable.cleaned("a\nb\u{1B}c", keepingLines: false) == "a b\u{FFFD}c")
    }

    @Test func jsonWritesEveryHiddenCharacterAsAnEscapeAndKeepsItsText() throws {
        let hidden =
            "\u{1B}]0;x\u{07}\u{7F}\u{85}\u{9B}\u{200E}\u{200F}\u{061C}"
            + "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}"
        let title = "Call " + hidden
        let text = "hi " + hidden + " there"
        let meeting = MeetingInfo(
            id: UUID(), started: Date(timeIntervalSince1970: 1_791_000_000), ended: nil,
            title: title, app: "Parley", minutes: 1, state: .ready, lineCount: 1, people: [])
        let line = MeetingLine(
            start: 0, end: 1, track: .you, speaker: "You", speakerID: nil, text: text, marks: [])
        let bytes = Answer.jsonLine(Answer.json(Answer.Shown(meeting: meeting, lines: [line])))
        #expect(bytes.allSatisfy { $0 >= 0x20 && $0 < 0x7F || $0 == 0x0A })
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any])
        let lines = try #require(object["lines"] as? [[String: Any]])
        #expect(object["title"] as? String == title)
        #expect(lines.first?["text"] as? String == text)
    }

    // ADR 0015 D17
    @Test func lineAndParagraphSeparatorsAndFormatCharactersAreHidden() throws {
        let hidden: [UInt32] = [
            0x2028, 0x2029, 0x00AD, 0x200B, 0x2060, 0x2061, 0x2064, 0x206A, 0x206F, 0xFEFF, 0xFFF9,
            0xFFFB, 0x110BD, 0xE0001, 0xE0041, 0xE007F,
        ]
        for value in hidden {
            let scalar = try #require(Unicode.Scalar(value))
            let name = "Dee" + String(scalar) + "Quill"
            #expect(Printable.hides(scalar), "U+\(String(value, radix: 16, uppercase: true))")
            #expect(Printable.cleaned(name, keepingLines: false) == "Dee\u{FFFD}Quill")
            #expect(Printable.cleaned(name, keepingLines: true) == "Dee\u{FFFD}Quill")
        }
    }

    @Test func emojiAndOtherScriptsPassUntouched() {
        let text =
            "Priya \u{1F469}\u{200D}\u{1F4BB} \u{0928}\u{092E}\u{0938}\u{094D}\u{0924}\u{0947}\n"
        #expect(Printable.cleaned(text, keepingLines: true) == text)
    }
}
