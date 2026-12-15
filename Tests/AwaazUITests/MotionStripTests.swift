import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D291
    @MainActor
    @Suite("Motion strips")
    struct MotionStrips {
        @Test func writingToCopied() async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.wordClock = { .distantPast }
                model.autoHides = false
                model.phase = .listening
                model.setTranscript(committed: "Look at the done button", volatile: "")
                model.phase = .writing
                model.isPresented = true
                let pill = PreviewView(model: model).padding(24)
                let size = Offscreen.Size.width(Brand.Panel.cardWidth + 48)
                let frames = Offscreen.frames(
                    of: pill, size: size, appearance: .dark,
                    change: {
                        model.phase = .carrying
                        // ADR 0013 D292
                        model.carryStartedAt = .distantFuture
                    }, for: .milliseconds(600))
                try Offscreen.writeStrip(frames, named: "pill-writing-to-copied")

                // ADR 0013 D428
                let covered = try #require(frames.last).elapsed
                #expect(
                    frames.count >= 2 && covered >= .milliseconds(600),
                    "the strip ends at \(covered)")
                let last = try #require(frames.last?.image)
                let settled = try #require(
                    Offscreen.image(pill, size: size, appearance: .dark)
                        .cgImage(forProposedRect: nil, context: nil, hints: nil))
                let difference = Sheet.difference(Sheet.Pixels(settled), Sheet.Pixels(last))
                let share = Double(difference.changed) / Double(settled.width * settled.height)
                #expect(share < 0.005, "the last frame differs from the settled render in \(share)")
            }
        }

        // ADR 0011 D390
        // ADR 0013 D443
        @Test func thePillWidensBeforeItGrowsTaller() async throws {
            try await UIWorld.run { _ in
                let card = try Self.grown(at: nil, textHeight: nil)
                let pill = Self.surface(in: card.before)
                let full = Self.surface(in: card.after)
                try #require(full.width > pill.width && full.height > pill.height)
                try #require(card.textHeight > 0)
                var frames = [Offscreen.Frame(elapsed: .zero, image: card.before)]
                var widthAhead = 0
                for ms in Self.moments {
                    let grown = try Self.grown(at: ms, textHeight: card.textHeight)
                    #expect(
                        grown.textHeight == card.textHeight,
                        "at \(ms) ms the text block moved the card's height a second time")
                    frames.append(Offscreen.Frame(elapsed: .milliseconds(ms), image: grown.after))
                    let box = Self.surface(in: grown.after)
                    let width = (box.width - pill.width) / (full.width - pill.width)
                    let height = (box.height - pill.height) / (full.height - pill.height)
                    #expect(width >= height - 0.03, "at \(ms) ms width \(width), height \(height)")
                    if width > height + 0.04 { widthAhead += 1 }
                }
                frames.append(Offscreen.Frame(elapsed: .seconds(1), image: card.after))
                try Offscreen.writeStrip(frames, named: "pill-grows-into-card")
                #expect(widthAhead > 0, "no moment caught the width ahead of the height")
            }
        }

        // ADR 0013 D443
        private static let moments = [28, 84, 140, 196, 252]

        private static func grown(
            at ms: Int?, textHeight: CGFloat?
        ) throws -> (
            before: CGImage, after: CGImage, textHeight: CGFloat
        ) {
            let model = PreviewModel()
            model.wordClock = { .distantPast }
            model.autoHides = false
            model.phase = .listening
            model.isPresented = true
            let size = CGSize(
                width: Brand.Panel.cardWidth + 2 * PreviewPanel.inset,
                height: PreviewPanel.maxCardHeight + 2 * PreviewPanel.inset)
            let drawn = Offscreen.settled(
                of: PinnedGrowth(model: model, at: ms.map { Double($0) / 1000 }),
                size: .fixed(size), appearance: .light,
                change: {
                    if let textHeight { model.textHeight = textHeight }
                    model.setTranscript(committed: "Look at the done button", volatile: "")
                }, mark: { surface(in: $0) },
                ready: { pill, now in model.textHeight > 0 && now != pill })
            let settled = try #require(
                drawn, "the card never held still \(ms ?? 0) ms into its growth")
            return (settled.before, settled.after, model.textHeight)
        }

        private static func surface(in image: CGImage) -> CGRect {
            let pixels = Sheet.Pixels(image)
            var (minX, minY, maxX, maxY) = (Int.max, Int.max, -1, -1)
            for y in 0..<pixels.height {
                for x in 0..<pixels.width {
                    let (r, g, b, _) = pixels.pixel(x, y)
                    guard r >= 253, g >= 253, b >= 253 else { continue }
                    (minX, minY) = (min(minX, x), min(minY, y))
                    (maxX, maxY) = (max(maxX, x), max(maxY, y))
                }
            }
            guard maxX >= 0 else { return .zero }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
    }
}

// ADR 0013 D443
private struct PinnedGrowth: View {
    let model: PreviewModel
    let at: TimeInterval?

    var body: some View {
        let growth = Brand.Motion.Growth.panel(opening: model.isCard, reduceMotion: false)
        PreviewView(model: model)
            .padding(PreviewPanel.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(pinned(Brand.Motion.panelGrow), value: model.isCard)
            .transaction(value: model.isCard) {
                $0.panelGrowth = at.map { at in
                    Brand.Motion.Growth(
                        width: Animation(PinnedTime(base: growth.width, at: at)),
                        height: Animation(PinnedTime(base: growth.height, at: at)),
                        words: Animation(PinnedTime(base: growth.words, at: at)))
                }
            }
            .animation(pinned(Brand.Motion.panelGrow), value: model.textHeight)
    }

    private func pinned(_ animation: Animation) -> Animation? {
        at.map { Animation(PinnedTime(base: animation, at: $0)) }
    }
}

// ADR 0013 D443
nonisolated private struct PinnedTime: CustomAnimation {
    let base: Animation
    let at: TimeInterval

    func animate<V: VectorArithmetic>(
        value: V, time _: TimeInterval, context: inout AnimationContext<V>
    ) -> V? {
        base.animate(value: value, time: at, context: &context)
    }
}
