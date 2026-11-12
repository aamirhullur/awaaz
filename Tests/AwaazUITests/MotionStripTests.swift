import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// Motion a snapshot cannot hold, rendered frame by frame into a strip under
    /// .build/motion-strip for a reviewer (2026-11-12: two captions overlapped for about 100 ms
    /// during Writing to Copied while every snapshot passed). The frames mid-flight depend on
    /// wall-clock timing, so only the settled end is checked.
    @MainActor
    @Suite("Motion strips")
    struct MotionStrips {
        @Test func writingToCopied() async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.autoHides = false
                model.phase = .listening
                model.setTranscript(committed: "Look at the done button", volatile: "")
                model.phase = .writing
                model.isPresented = true
                // The words arrive with a stagger; the change waits until every one has.
                try await Task.sleep(for: .seconds(2))
                let pill = PreviewView(model: model).padding(24)
                let size = Offscreen.Size.width(Brand.Panel.cardWidth + 48)
                let frames = Offscreen.frames(
                    of: pill, size: size, appearance: .dark,
                    change: {
                        model.phase = .carrying
                        // Ahead of now, so the carry's ring is held full in every frame.
                        model.carryStartedAt = .distantFuture
                    }, for: .milliseconds(600))
                try Offscreen.writeStrip(frames, named: "pill-writing-to-copied")

                #expect(frames.count >= 10, "captured \(frames.count) frames")
                let last = try #require(frames.last?.image)
                let settled = try #require(
                    Offscreen.image(pill, size: size, appearance: .dark)
                        .cgImage(forProposedRect: nil, context: nil, hints: nil))
                let difference = Sheet.difference(Sheet.Pixels(settled), Sheet.Pixels(last))
                let share = Double(difference.changed) / Double(settled.width * settled.height)
                #expect(share < 0.005, "the last frame differs from the settled render in \(share)")
            }
        }
    }
}
