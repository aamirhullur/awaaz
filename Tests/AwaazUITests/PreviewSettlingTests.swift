import AppKit
import Observation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D443
    @MainActor
    @Suite("Preview settling")
    struct PreviewSettlingTests {
        @Observable
        final class Stage {
            var text = PreviewText()

            func say(_ committed: String, _ volatile: String = "", at now: Date = .now) {
                text.show(
                    committed: committed, volatile: volatile, at: now,
                    firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive)
            }
        }

        private struct Shown: View {
            let stage: Stage

            var body: some View {
                PreviewTextBlock(
                    text: stage.text, isRunning: true, width: 300, height: 20,
                    onNaturalHeight: { _ in }
                )
                .frame(width: 300, height: 24)
            }
        }

        private static let size = CGSize(width: 300, height: 24)

        private static func still(_ committed: String, _ volatile: String = "") throws -> [UInt8] {
            let stage = Stage()
            stage.say(committed, volatile, at: .distantPast)
            let image = Offscreen.image(
                Shown(stage: stage), size: .fixed(size), appearance: .light)
            return Sheet.Pixels(
                try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            ).bytes
        }

        private static func film(
            _ stage: Stage, _ change: @escaping () -> Void
        ) -> [[UInt8]] {
            Offscreen.frames(
                of: Shown(stage: stage), size: .fixed(size), appearance: .light, change: change,
                every: .milliseconds(10), for: .milliseconds(900)
            ).map { Sheet.Pixels($0.image).bytes }
        }

        @Test func wordsThatRestedMoveAgainAndEndWhole() throws {
            let stage = Stage()
            stage.say("please move", at: .distantPast)
            let frames = Self.film(stage) { stage.say("please move the garden") }
            #expect(frames.first == (try Self.still("please move")))
            #expect(frames.last == (try Self.still("please move the garden")))
            #expect(Set(frames).count > 2, "the new words fade in")
        }

        @Test func aWordThatFirmsEndsFirm() throws {
            let stage = Stage()
            stage.say("please", "move", at: .distantPast)
            let frames = Self.film(stage) { stage.say("please move") }
            #expect(frames.first == (try Self.still("please", "move")))
            #expect(frames.last == (try Self.still("please move")))
            #expect(Set(frames).count > 2, "the word turns firm by steps")
        }

        @Test func aWordChangedInPlaceShowsAtOnce() throws {
            let stage = Stage()
            stage.say("please", "mo", at: .distantPast)
            let frames = Self.film(stage) { stage.say("please", "move") }
            #expect(frames.last == (try Self.still("please", "move")))
        }

        @Test func aRewriteEndsAsItsWords() throws {
            let stage = Stage()
            stage.say("please move it", at: .distantPast)
            let frames = Self.film(stage) {
                stage.text.write(
                    "Please move", isFinal: true, at: .now, out: Brand.Motion.textSettleOut,
                    in: Brand.Motion.textSettleIn)
            }
            #expect(frames.last == (try Self.still("Please move")))
            #expect(Set(frames).count > 2, "the old words leave and the new ones appear")
        }
    }
}
