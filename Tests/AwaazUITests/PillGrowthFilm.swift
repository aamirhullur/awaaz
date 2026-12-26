import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct PillGrowthFilm {
        static let size = CGSize(
            width: Brand.Panel.cardWidth + 2 * PreviewPanel.inset,
            height: PreviewPanel.maxCardHeight + 2 * PreviewPanel.inset)

        @Test(arguments: [false, true]) func theWholePillGrowsAsItDid(calm: Bool) throws {
            defer { PreviewView.old = false }
            let counts = [0, 6, 14, 24, 36, 47, 58, 70, 150, 160, 170, 180, 190, 200, 600, 20]
            let moments: [Double] = [0.03, 0.08, 0.14, 0.2]
            var moving = 0
            for (from, to) in zip(counts, counts.dropFirst()) {
                var heights: [Int] = []
                for at in moments {
                    PreviewView.old = true
                    let old = try Self.shot(from: from, to: to, at: at, calm: calm)
                    PreviewView.old = false
                    let new = try Self.shot(from: from, to: to, at: at, calm: calm)
                    let changed = old.bytes == new.bytes ? 0 : Sheet.difference(old, new).changed
                    #expect(changed == 0, "\(from) to \(to) words at \(at)")
                    heights.append(Self.top(of: old))
                }
                if Set(heights).count > 1 { moving += 1 }
                PillTailBenchmark.say(
                    "film calm \(calm), \(from) to \(to) words: card top at each moment \(heights)")
            }
            #expect(moving >= 4, "\(moving) steps caught the card between two heights")
        }

        private static func shot(
            from: Int, to: Int, at: Double, calm: Bool
        ) throws -> Sheet.Pixels {
            let model = PreviewModel()
            model.wordClock = { .distantPast }
            model.autoHides = false
            model.phase = .listening
            model.setTranscript(committed: PillTailBenchmark.said(from), volatile: "")
            model.isPresented = true
            let pin = FilmPin()
            let shown = Offscreen.settled(
                of: FilmedPill(model: model, pin: pin)
                    .environment(\._accessibilityReduceMotion, calm),
                size: .fixed(size), appearance: .light,
                change: {
                    pin.at = at
                    model.setTranscript(committed: PillTailBenchmark.said(to), volatile: "")
                }, mark: { overCaption($0).bytes }, ready: { $0 != $1 })
            let settled = try #require(shown, "\(from) to \(to) never held still")
            return overCaption(settled.after)
        }

        // The caption row holds the microphone trace, which moves with the real clock.
        private static func overCaption(_ image: CGImage) -> Sheet.Pixels {
            let height =
                image.height - Int((PreviewPanel.inset + Brand.Panel.captionRowHeight).rounded(.up))
            let part = CGRect(x: 0, y: 0, width: image.width, height: height)
            return Sheet.Pixels(image.cropping(to: part) ?? image)
        }

        private static func top(of pixels: Sheet.Pixels) -> Int {
            for y in 0..<pixels.height {
                let (r, g, b, _) = pixels.pixel(pixels.width / 2, y)
                if r >= 253, g >= 253, b >= 253 { return y }
            }
            return -1
        }
    }
}

@MainActor
@Observable
private final class FilmPin {
    var at: Double?
}

private struct FilmedPill: View {
    let model: PreviewModel
    let pin: FilmPin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let grow = Brand.Motion.animation(
            Brand.Motion.panelGrow, Brand.Motion.Reduced.panelGrow, reduceMotion: reduceMotion)
        let growth = Brand.Motion.Growth.panel(opening: model.isCard, reduceMotion: reduceMotion)
        PreviewView(model: model)
            .padding(PreviewPanel.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(pinned(grow), value: model.isCard)
            .transaction(value: model.isCard) {
                $0.panelGrowth = pin.at.map { at in
                    Brand.Motion.Growth(
                        width: Animation(FilmTime(base: growth.width, at: at)),
                        height: Animation(FilmTime(base: growth.height, at: at)),
                        words: Animation(FilmTime(base: growth.words, at: at)))
                }
            }
            .animation(pinned(grow), value: model.textHeight)
    }

    private func pinned(_ animation: Animation) -> Animation? {
        pin.at.map { Animation(FilmTime(base: animation, at: $0)) }
    }
}

nonisolated private struct FilmTime: CustomAnimation {
    let base: Animation
    let at: TimeInterval

    func animate<V: VectorArithmetic>(
        value: V, time _: TimeInterval, context: inout AnimationContext<V>
    ) -> V? {
        base.animate(value: value, time: at, context: &context)
    }
}
