import Foundation

// ADR 0016 D3
struct WindowFeed {
    static let sampleRate = 16_000

    enum Slice: Equatable {
        case audio(ArraySlice<Float>)
        case gap(Int)

        var count: Int {
            switch self {
            case .audio(let samples): samples.count
            case .gap(let count): count
            }
        }
    }

    struct Ready: Equatable {
        var run: [Int] = []
        var skipped = 0
        var waits = false
        var next: Int
    }

    let window: Int
    let step: Int
    private(set) var tail: [Float] = []
    private(set) var tailStart = 0
    private(set) var received = 0
    private(set) var next = 0
    private(set) var gaps: [Range<Int>] = []
    private(set) var mostHeld = 0
    private(set) var skipped = 0
    private(set) var waiting = false

    init(window: Int, step: Int) {
        precondition(window > 0 && step > 0 && step <= window, "windows overlap or touch")
        self.window = window
        self.step = step
    }

    static func sample(at time: TimeInterval) -> Int {
        precondition(time.isFinite, "a piece starts at a time")
        return Int((time * Double(sampleRate)).rounded())
    }

    var audio: FeedAudio { FeedAudio(start: tailStart, samples: tail) }

    var hasReady: Bool { !waiting && next + window <= received }

    // ADR 0016 D5
    func slices(of samples: [Float], at start: Int) -> [Slice] {
        var slices: [Slice] = []
        var gap = start - received
        while gap > 0 {
            slices.append(.gap(min(gap, window)))
            gap -= window
        }
        var index = samples.startIndex + min(samples.count, max(0, received - start))
        while index < samples.endIndex {
            let end = min(index + window, samples.endIndex)
            slices.append(.audio(samples[index..<end]))
            index = end
        }
        return slices
    }

    // ADR 0016 D5
    mutating func append(_ slice: Slice) {
        precondition(!hasReady, "the windows ready run before more audio is appended")
        switch slice {
        case .audio(let samples):
            tail.append(contentsOf: samples)
        case .gap(let count):
            tail.append(contentsOf: repeatElement(0, count: count))
            if let last = gaps.last, last.upperBound == received {
                gaps[gaps.count - 1] = last.lowerBound..<(received + count)
            } else {
                gaps.append(received..<(received + count))
            }
        }
        received += slice.count
        mostHeld = max(mostHeld, tail.count)
    }

    // ADR 0016 D7
    func ready(final: Bool, silentUntil end: Int = 0, silenceGoesOn: Bool = false) -> Ready {
        var ready = Ready(next: next)
        while final ? ready.next < received : ready.next + window <= received {
            if skippable(ready.next, silentUntil: end) {
                ready.skipped += 1
            } else if !final && silenceGoesOn && mayTurnSkippable(ready.next) {
                // ADR 0016 D25
                ready.waits = true
                break
            } else {
                ready.run.append(ready.next)
            }
            ready.next += step
        }
        return ready
    }

    // ADR 0016 D6
    func skippable(_ offset: Int, silentUntil end: Int = 0) -> Bool {
        let reach = max(0, offset - window + step)..<(offset + 2 * window - step)
        return gaps.contains { gap in
            let silent = gap.upperBound == received ? max(gap.upperBound, end) : gap.upperBound
            return gap.lowerBound <= reach.lowerBound && reach.upperBound <= silent
        }
    }

    // ADR 0016 D25
    func mayTurnSkippable(_ offset: Int) -> Bool {
        guard let gap = gaps.last, gap.upperBound == received else { return false }
        return gap.lowerBound <= max(0, offset - window + step)
    }

    mutating func advance(past ready: Ready) {
        precondition(ready.next >= next, "windows are decided once, in order")
        next = ready.next
        skipped += ready.skipped
        waiting = ready.waits
        let drop = min(max(0, next - tailStart), tail.count)
        tail.removeFirst(drop)
        tailStart += drop
        gaps.removeAll { $0.upperBound <= next - window + step }
    }
}
