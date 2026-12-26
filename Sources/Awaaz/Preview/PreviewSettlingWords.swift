import SwiftUI

// ADR 0011 D443
struct PreviewSettlingWords: View {
    let text: PreviewText
    let words: PreviewTail
    let leaving: PreviewTail
    let isRunning: Bool
    let onNaturalHeight: (CGFloat) -> Void
    @State private var settled: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let settlesAt = settlesAt
        let rests = BenchSwitch.shared.still && settled == settlesAt
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning || rests)) { timeline in
            let now = rests ? Date.distantFuture : timeline.date
            PreviewDrawnWords(tail: text.isLeaving(at: now) ? leaving : words, now: now)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { natural in
                    onNaturalHeight(natural)
                }
        }
        .task(id: settlesAt) {
            let left = settlesAt.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled else { return }
            settled = settlesAt
        }
    }

    private var settlesAt: Date {
        text.settlesAt(
            firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
            arrive: reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive,
            in: reduceMotion ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn)
    }
}
