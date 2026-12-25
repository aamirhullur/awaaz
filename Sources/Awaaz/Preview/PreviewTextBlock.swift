import SwiftUI

// ADR 0011 D281
struct PreviewTextBlock: View, Equatable {
    // ADR 0011 D425
    private final class Lines {
        var words = PreviewLines()
        var leaving = PreviewLines()
    }

    let text: PreviewText
    let isRunning: Bool
    let width: CGFloat
    let height: CGFloat
    let onNaturalHeight: (CGFloat) -> Void
    @State private var lines = Lines()

    // ADR 0011 D428
    static func == (lhs: PreviewTextBlock, rhs: PreviewTextBlock) -> Bool {
        lhs.text == rhs.text && lhs.isRunning == rhs.isRunning && lhs.width == rhs.width
            && lhs.height == rhs.height
    }

    var body: some View {
        let leaving = leavingTail
        let words = lines.words.tail(of: text.words, width: width)
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { timeline in
            let _ = PreviewView.ticks += 1
            let tail = text.isLeaving(at: timeline.date) ? leaving : words
            PreviewDrawnWords(tail: tail, now: tail.moment(at: timeline.date))
                .equatable()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { natural in
                    onNaturalHeight(natural)
                }
        }
        .frame(height: min(height, Self.maxHeight), alignment: .bottom)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.words.map(\.text).joined())
    }

    // ADR 0011 D425
    private var leavingTail: PreviewTail {
        if text.leaving.isEmpty {
            lines.leaving = lines.words
            return PreviewTail(words: [], dropped: 0)
        }
        return lines.leaving.tail(of: text.leaving, width: width)
    }

    static let maxHeight = CGFloat(Brand.Panel.maxVisibleLines) * Brand.Font.Leading.previewText
}
