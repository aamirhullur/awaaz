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
        @Test(.drawsInTime) func thePillWidensBeforeItGrowsTaller() async throws {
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

                let boxes = frames.map { Self.surface(in: $0.image) }
                let pill = try #require(boxes.first)
                let card = try #require(boxes.last)
                try #require(card.width > pill.width && card.height > pill.height)
                let growing = zip(frames, boxes).dropFirst().dropLast().compactMap {
                    (frame, box) -> (ms: Int, width: CGFloat, height: CGFloat)? in
                    let width = (box.width - pill.width) / (card.width - pill.width)
                    let height = (box.height - pill.height) / (card.height - pill.height)
                    guard height > 0.1, height < 0.9 else { return nil }
                    return (Int(frame.elapsed / .milliseconds(1)), width, height)
                }
                try #require(
                    growing.count >= 3,
                    "only \(growing.count) frames landed while the card grew; the renderer stalled")
                var widthAhead = 0
                for (ms, width, height) in growing {
                    #expect(width >= height - 0.03, "at \(ms) ms width \(width), height \(height)")
                    if width > height + 0.04 { widthAhead += 1 }
                }
                #expect(widthAhead > 0, "no frame caught the width ahead of the height")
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
