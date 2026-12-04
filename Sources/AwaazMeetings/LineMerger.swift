// ADR 0017 D4
/// Orders the lines of both tracks, and drops a You line that is the call's echo: the call heard by the microphone off the Mac's speakers.
public struct LineMerger: Sendable {
    // ADR 0017 D5
    /// The share of a You line's words the call said in the same span, at or above which it is the call's echo.
    public static let echoOverlap = 0.6
    // ADR 0017 D6
    /// How far apart in seconds the same words can sit on the two tracks and still be one saying.
    public static let slack = 1.0
    // ADR 0017 D7
    static let kept = 120.0

    private var held: [HeardLine] = []
    private var calls: [HeardLine] = []
    private var callThrough = -Double.infinity
    /// How many You lines were dropped as the call's echo.
    public private(set) var echoes = 0

    /// Creates a merger for one meeting.
    public init() {}

    /// Takes one heard line, with whether the call played on the Mac's speakers when it was said, and returns the lines now settled in start order; on speakers a You line waits until `callHeard(through:)` passes it.
    public mutating func add(_ line: HeardLine, onSpeakers: Bool) -> [HeardLine] {
        switch line.track {
        case .call:
            calls.append(line)
            let newest = calls.map(\.end).max() ?? line.end
            calls.removeAll { $0.end < newest - Self.kept }
            return ([line] + settle()).sorted(by: Self.order)
        case .you:
            guard onSpeakers else { return ([line] + settle()).sorted(by: Self.order) }
            held.append(line)
            return settle()
        }
    }

    /// Notes that every call line starting before `seconds` has been added, and returns the You lines that settles, in start order.
    public mutating func callHeard(through seconds: Double) -> [HeardLine] {
        callThrough = max(callThrough, seconds)
        return settle()
    }

    /// Settles every line still held, as when the meeting ends, and returns the ones kept in start order.
    public mutating func finish() -> [HeardLine] {
        callThrough = .infinity
        return settle()
    }

    /// Whether the You line `line` is the echo of the call lines `calls`: most of its words are the call's own, said in the same span, and it was quieter.
    public static func isEcho(_ line: HeardLine, of calls: [HeardLine]) -> Bool {
        guard line.track == .you else { return false }
        let near = calls.filter { $0.track == .call && overlaps($0, line) }
        guard let loudest = near.map(\.level).max(), line.level < loudest else { return false }
        return share(of: line, saidIn: near) >= echoOverlap
    }

    static func share(of line: HeardLine, saidIn calls: [HeardLine]) -> Double {
        let from = line.start - slack
        let to = line.end + slack
        var said: [String: Int] = [:]
        for word in calls.filter({ overlaps($0, line) }).flatMap(\.words)
        where word.end >= from && word.start <= to {
            for key in keys(of: word.text) {
                said[key, default: 0] += 1
            }
        }
        let words = line.words.flatMap { keys(of: $0.text) }
        guard !words.isEmpty else { return 0 }
        var matched = 0
        for word in words where said[word, default: 0] > 0 {
            said[word, default: 0] -= 1
            matched += 1
        }
        return Double(matched) / Double(words.count)
    }

    static func keys(of word: String) -> [String] {
        word.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    private static func overlaps(_ call: HeardLine, _ line: HeardLine) -> Bool {
        call.start < line.end + slack && call.end > line.start - slack
    }

    private static func order(_ first: HeardLine, _ second: HeardLine) -> Bool {
        (first.start, first.end) < (second.start, second.end)
    }

    private mutating func settle() -> [HeardLine] {
        var ready: [HeardLine] = []
        var waiting: [HeardLine] = []
        for line in held {
            if Self.isEcho(line, of: calls) {
                echoes += 1
            } else if line.end + Self.slack <= callThrough {
                ready.append(line)
            } else {
                waiting.append(line)
            }
        }
        held = waiting
        return ready.sorted(by: Self.order)
    }
}
