import Foundation

struct HistoryDayStats: Equatable {
    let takes: Int
    let words: Int
    let speaking: Duration

    init(_ rows: [HistoryRow]) {
        takes = rows.count
        words = rows.reduce(0) { $0 + $1.wordCount }
        speaking = rows.reduce(.zero) { $0 + $1.duration }
    }

    var metaLine: String {
        let takes = takes == 1 ? "1 take" : "\(takes.formatted()) takes"
        let words = words == 1 ? "1 word" : "\(words.formatted()) words"
        return "\(takes), \(words), \(speakingLabel) of speaking"
    }

    var speakingLabel: String {
        let seconds = Int(speaking.seconds.rounded())
        guard seconds >= 60 else { return "\(seconds) s" }
        let rest = seconds % 60
        return rest == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(rest) s"
    }
}
