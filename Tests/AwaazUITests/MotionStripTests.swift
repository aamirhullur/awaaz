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

                let last = try #require(frames.last?.image)
                let settled = try #require(
                    Offscreen.image(pill, size: size, appearance: .dark)
                        .cgImage(forProposedRect: nil, context: nil, hints: nil))
                let difference = Sheet.difference(Sheet.Pixels(settled), Sheet.Pixels(last))
                let share = Double(difference.changed) / Double(settled.width * settled.height)
                #expect(share < 0.005, "the last frame differs from the settled render in \(share)")
            }
        }

        @Test func thePillGrowsIntoTheCard() async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.wordClock = { .distantPast }
                model.autoHides = false
                model.phase = .listening
                model.isPresented = true
                let size = CGSize(
                    width: Brand.Panel.cardWidth + 2 * PreviewPanel.inset,
                    height: PreviewPanel.maxCardHeight + 2 * PreviewPanel.inset)
                let frames = Offscreen.frames(
                    of: PreviewRoot(model: model), size: .fixed(size), appearance: .light,
                    change: {
                        model.setTranscript(committed: "Look at the done button", volatile: "")
                    }, every: .milliseconds(8), for: .milliseconds(450))
                try Offscreen.writeStrip(frames, named: "pill-grows-into-card")

                let pill = try #require(frames.first.map { Self.surface(in: $0.image) })
                let card = try #require(frames.last.map { Self.surface(in: $0.image) })
                #expect(
                    card.width > pill.width && card.height > pill.height,
                    "the strip ends at \(card.size) from a pill of \(pill.size)")
            }
        }

        // ADR 0011 D390
        @Test func eachSideTakesItsOwnSpringInTheUpdateThatOpensTheCard() async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.wordClock = { .distantPast }
                model.autoHides = false
                model.phase = .listening
                model.isPresented = true
                let probe = PanelGrowthProbe()
                let size = CGSize(
                    width: Brand.Panel.cardWidth + 2 * PreviewPanel.inset,
                    height: PreviewPanel.maxCardHeight + 2 * PreviewPanel.inset)
                var wasCard = true
                _ = Offscreen.frames(
                    of: PreviewRoot(model: model).environment(\.panelGrowthProbe, probe),
                    size: .fixed(size), appearance: .light,
                    change: {
                        wasCard = model.isCard
                        probe.forget()
                        model.setTranscript(committed: "Look at the done button", volatile: "")
                    }, every: .milliseconds(8), for: .milliseconds(100))

                let open = Brand.Motion.CardOpen.growth
                try #require(!wasCard && model.isCard, "the pill never became the card")
                try #require(open.width != open.height, "the two sides share one spring")
                let growing = probe.sightings.filter(\.fromGrowth)
                let width = growing.first { $0.axis == .horizontal }
                let height = growing.first { $0.axis == .vertical }
                #expect(
                    width?.animation == open.width,
                    "the width took \(String(describing: width?.animation))")
                #expect(
                    height?.animation == open.height,
                    "the height took \(String(describing: height?.animation))")
            }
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
