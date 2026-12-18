import Foundation
import Testing

@testable import AwaazParakeet

// ADR 0013 D452
@Suite struct ListenProbeTests {
    typealias Token = ListenWindow.Token

    private func window(
        _ tokens: [Token], frames: Int = 10, samples: [Float]? = nil
    ) -> ListenWindow {
        ListenWindow.listening(
            to: tokens, frames: frames, dimension: 2, frameSeconds: 0.08,
            samples: (samples ?? [Float](repeating: 0.1, count: frames * 4))[...],
            samplesPerFrame: 4
        ) { channel, frame in
            channel == 0 ? Float(frame) : Float(frame * frame)
        }
    }

    @Test func piecesJoinIntoWordsAndPunctuationStaysWithTheWordBefore() {
        let heard = window([
            Token(piece: " we", frame: 1, confidence: 0.9, entropy: 0.1),
            Token(piece: " sh", frame: 3, confidence: 0.6, entropy: 0.4),
            Token(piece: "ipped", frame: 4, confidence: 0.8, entropy: 0.2),
            Token(piece: ".", frame: 7, confidence: 0.7, entropy: 0.3),
        ])
        #expect(heard.words.map(\.text) == ["we", "shipped."])
        #expect(heard.words[1].confidence == 0.6)
        #expect(heard.words[1].entropy == 0.4)
    }

    @Test func aWordSpansItsLetteredFramesAndItsGapRunsToTheNextWord() {
        let heard = window([
            Token(piece: " we", frame: 1, confidence: 1, entropy: nil),
            Token(piece: ",", frame: 2, confidence: 1, entropy: nil),
            Token(piece: " go", frame: 5, confidence: 1, entropy: nil),
            Token(piece: " now", frame: 6, confidence: 1, entropy: nil),
        ])
        let we = heard.words[0]
        #expect(we.firstFrame == 1)
        #expect(we.lastFrame == 1)
        #expect(we.gapFrames == 3)
        #expect(we.vector == [1, 1])
        #expect(we.gapVector == [3, 29.0 / 3])
        #expect(we.entropy == nil)
        let go = heard.words[1]
        #expect(go.gapFrames == 0)
        #expect(go.gapEnergy == nil)
        #expect(go.gapVector == [6, 36])
        #expect(heard.words[2].gapFrames == 3)
    }

    @Test func aMultiFrameWordAveragesEveryFrame() {
        let heard = window([
            Token(piece: " some", frame: 2, confidence: 1, entropy: nil),
            Token(piece: "thing", frame: 4, confidence: 1, entropy: nil),
        ])
        #expect(heard.words[0].vector == [3, 29.0 / 3])
    }

    @Test func loudnessReadsTheWordsSamplesAndTheGapsApart() throws {
        var samples = [Float](repeating: 0, count: 40)
        for index in 4..<8 { samples[index] = 0.5 }
        let heard = window(
            [
                Token(piece: " hi", frame: 1, confidence: 1, entropy: nil),
                Token(piece: " there", frame: 6, confidence: 1, entropy: nil),
            ], samples: samples)
        #expect(abs(heard.words[0].energy - 10 * log10(0.25)) < 0.01)
        let gap = try #require(heard.words[0].gapEnergy)
        #expect(gap < -90)
    }

    @Test func entropyIsZeroForOneSureChoiceAndOneForAnEvenSpread() throws {
        let sure = try #require(ListenWindow.entropy(ofLogits: [40, 0, 0, 0]))
        let even = try #require(ListenWindow.entropy(ofLogits: [2, 2, 2, 2]))
        #expect(sure < 0.001)
        #expect(abs(even - 1) < 0.001)
        #expect(ListenWindow.entropy(ofLogits: [3]) == nil)
    }

    @Test func framesPastTheValidEndAreClamped() {
        let heard = window([Token(piece: " late", frame: 12, confidence: 1, entropy: nil)])
        #expect(heard.words[0].firstFrame == 9)
        #expect(heard.words[0].lastFrame == 9)
        #expect(heard.words[0].gapFrames == 0)
    }
}
