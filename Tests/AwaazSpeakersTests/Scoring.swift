import Foundation

@testable import AwaazSpeakers

enum Scoring {
    static let step = 0.01

    static func turns(_ sorting: SpeakerSorting) -> [Fixture.Turn] {
        sorting.spans.map {
            Fixture.Turn(start: $0.start, end: $0.end, speaker: "voice \($0.speaker)")
        }
    }

    static func turns(_ result: DiarizationResult, until end: Double) -> [Fixture.Turn] {
        turns(SpeakerSorting(result, until: end))
    }

    static func der(reference: [Fixture.Turn], hypothesis: [Fixture.Turn]) -> Double {
        let end = (reference + hypothesis).map(\.end).max() ?? 0
        let count = Int(end / step) + 1
        let truth = frames(reference, count)
        let heard = frames(hypothesis, count)
        var together: [String: [String: Int]] = [:]
        for index in 0..<count {
            for voice in heard[index] {
                for speaker in truth[index] {
                    together[voice, default: [:]][speaker, default: 0] += 1
                }
            }
        }
        let mapping = bestMapping(
            voices: Set(hypothesis.map(\.speaker)).sorted(),
            speakers: Set(reference.map(\.speaker)).sorted(), together: together)
        var total = 0
        var errors = 0
        for index in 0..<count {
            let correct = Set(heard[index].compactMap { mapping[$0] }).intersection(truth[index])
                .count
            total += truth[index].count
            errors += max(truth[index].count, heard[index].count) - correct
        }
        return total == 0 ? 0 : Double(errors) / Double(total)
    }

    private static func frames(_ turns: [Fixture.Turn], _ count: Int) -> [Set<String>] {
        var frames = [Set<String>](repeating: [], count: count)
        for turn in turns {
            let first = Int((turn.start / step).rounded())
            let last = min(count, Int((turn.end / step).rounded()))
            for index in first..<max(first, last) {
                frames[index].insert(turn.speaker)
            }
        }
        return frames
    }

    private static func bestMapping(
        voices: [String], speakers: [String], together: [String: [String: Int]]
    ) -> [String: String] {
        let size = max(voices.count, speakers.count)
        var overlaps = [Int](repeating: 0, count: size * size)
        for (row, voice) in voices.enumerated() {
            for (column, speaker) in speakers.enumerated() {
                overlaps[row * size + column] = together[voice]?[speaker] ?? 0
            }
        }
        let largestOverlap = overlaps.max() ?? 0
        let assignment = HungarianAssignment.solve(
            costSquare: overlaps.map { largestOverlap - $0 }, n: size)
        var mapping: [String: String] = [:]
        for (row, voice) in voices.enumerated() where speakers.indices.contains(assignment[row]) {
            mapping[voice] = speakers[assignment[row]]
        }
        return mapping
    }
}
