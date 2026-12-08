import Foundation

/// When Google Meet showed each person speaking in one meeting, in seconds from the meeting's start, and the names those marks give its call lines and voices.
public struct MeetMarks: Sendable, Equatable {
    /// One stretch Meet showed one person speaking.
    public struct Mark: Sendable, Equatable {
        public let name: String
        public let start: Double
        public let end: Double

        /// Creates a mark.
        public init(name: String, start: Double, end: Double) {
            self.name = name
            self.start = start
            self.end = end
        }
    }

    /// One call line: when it was said and, once the call's voices are sorted, whose voice it is.
    public struct Line: Sendable, Equatable {
        public let start: Double
        public let end: Double
        public let voice: Int?

        /// Creates a line.
        public init(start: Double, end: Double, voice: Int? = nil) {
            self.start = start
            self.end = end
            self.voice = voice
        }
    }

    /// The names the marks give a call's voices, and the lines that have no voice.
    public struct Naming: Sendable, Equatable {
        /// A name for each voice the marks name.
        public let voices: [Int: String]
        /// A name for each line, in the order given, for the lines with no voice; nil when the marks name no one.
        public let lines: [String?]
    }

    // ADR 0017 D42
    /// The lags tried between Meet's marks and the call track, Meet's late: the marks are shifted back by the one that lines them up best.
    public static let lags: [Double] = Array(stride(from: -1.0, through: 2.0, by: 0.125))
    /// A line takes a name only when its marks cover this share of it...
    public static let leastShare = 0.3
    /// ...and this share more than the next name's.
    public static let leastMargin = 0.15
    /// A voice takes a name only when its marks cover `leastShare` of its lines and the name holds at least this share of its marked time.
    public static let leastVoiceShare = 0.5

    /// The marks, in the order they began.
    public let marks: [Mark]
    private let latestEnd: [Double]

    /// Marks from their parts.
    public init(_ marks: [Mark]) {
        self.marks = marks.filter { $0.end > $0.start }.sorted {
            ($0.start, $0.end, $0.name) < ($1.start, $1.end, $1.name)
        }
        var latest = -Double.infinity
        latestEnd = self.marks.map { mark in
            latest = max(latest, mark.end)
            return latest
        }
    }

    /// The marks of a Meet record, in seconds since `start`; a turn still open ends at `now`.
    public init(_ signals: MeetSignals, since start: Date, now: Date) {
        self.init(
            signals.turns.map { turn in
                Mark(
                    name: turn.name, start: turn.start.timeIntervalSince(start),
                    end: (turn.end ?? max(now, turn.start)).timeIntervalSince(start))
            })
    }

    /// Whether there are no marks.
    public var isEmpty: Bool { marks.isEmpty }

    // ADR 0017 D42
    /// The lag, from `lags`, that lines the marks up best with `lines`: the one under which the marks overlap them the most, the smallest such on a tie.
    public func lag(over lines: [Line]) -> Double {
        guard !marks.isEmpty, !lines.isEmpty else { return 0 }
        var best = (lag: 0.0, covered: -1.0)
        for lag in Self.lags.sorted(by: { (abs($0), $0) < (abs($1), $1) }) {
            let covered = lines.reduce(0) { total, line in
                total + overlap(from: line.start, to: line.end, lag: lag).values.reduce(0, +)
            }
            if covered > best.covered + 1e-9 { best = (lag, covered) }
        }
        return best.lag
    }

    /// The seconds each name was marked from `start` to `end`, the marks shifted back by `lag`.
    public func overlap(from start: Double, to end: Double, lag: Double) -> [String: Double] {
        var covered: [String: Double] = [:]
        let from = start + lag
        let to = end + lag
        var index = firstEndingAfter(from)
        while index < marks.count, marks[index].start < to {
            let mark = marks[index]
            let seconds = min(mark.end, to) - max(mark.start, from)
            if seconds > 0 { covered[mark.name, default: 0] += seconds }
            index += 1
        }
        return covered
    }

    // ADR 0017 D42
    /// The name the marks give the line from `start` to `end`: the one marked over most of it, when it covers `leastShare` of it and `leastMargin` more than the next; nil when no name is that clear.
    public func name(from start: Double, to end: Double, lag: Double) -> String? {
        let length = end - start
        guard length > 0 else { return nil }
        let ranked = overlap(from: start, to: end, lag: lag).sorted {
            ($0.value, $1.key) > ($1.value, $0.key)
        }
        guard let best = ranked.first else { return nil }
        let next = ranked.dropFirst().first?.value ?? 0
        guard best.value >= Self.leastShare * length,
            best.value - next >= Self.leastMargin * length
        else { return nil }
        return best.key
    }

    // ADR 0017 D43
    /// The names the marks give a call's lines once its voices are sorted: each voice the name marked over most of its lines, when its marks cover `leastShare` of its lines and that name holds `leastVoiceShare` of their marked time; each line with no voice its own name.
    public func names(of lines: [Line]) -> Naming {
        let lag = lag(over: lines)
        var marked: [Int: [String: Double]] = [:]
        var said: [Int: Double] = [:]
        var own: [String?] = []
        for line in lines {
            guard let voice = line.voice else {
                own.append(name(from: line.start, to: line.end, lag: lag))
                continue
            }
            said[voice, default: 0] += line.end - line.start
            for (name, seconds) in overlap(from: line.start, to: line.end, lag: lag) {
                marked[voice, default: [:]][name, default: 0] += seconds
            }
        }
        var voices: [Int: String] = [:]
        for (voice, names) in marked {
            let total = names.values.reduce(0, +)
            guard
                let best = names.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }),
                total > 0, total >= Self.leastShare * said[voice, default: 0],
                best.value >= Self.leastVoiceShare * total
            else { continue }
            voices[voice] = best.key
        }
        return Naming(voices: voices, lines: own)
    }

    private func firstEndingAfter(_ time: Double) -> Int {
        var low = 0
        var high = latestEnd.count
        while low < high {
            let middle = (low + high) / 2
            if latestEnd[middle] > time { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
