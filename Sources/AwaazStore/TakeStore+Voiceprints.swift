import Foundation
import GRDB

/// What one named person sounds like, learned from the meetings that named their voice.
public struct Voiceprint: Sendable, Equatable {
    public let name: String
    /// The mean of their voices' unit embeddings, weighted by speech.
    public let embedding: [Float]
    /// Seconds of their speech it was learned from.
    public let speech: TimeInterval

    /// Creates a voiceprint.
    public init(name: String, embedding: [Float], speech: TimeInterval) {
        self.name = name
        self.embedding = embedding
        self.speech = speech
    }
}

extension TakeStore {
    // ADR 0007 D114
    /// The least speech a voiceprint is learned from; a shorter one is too noisy to name anyone by.
    public static let voiceprintSpeech: TimeInterval = 30

    // ADR 0007 D114
    /// One voiceprint per name, sorted by name: the stored voices the person gave that name, by typing it or taking a voiceprint's offer, once they hold `voiceprintSpeech`, and until then those and the voices Meet gave it; a name with under `voiceprintSpeech` of speech has none.
    public func voiceprints() throws -> [Voiceprint] {
        let rows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT name, nameSource, voice, speechSeconds FROM meeting_speakers
                    WHERE voice IS NOT NULL AND name IS NOT NULL AND nameSource IN (?, ?, ?)
                    ORDER BY name, id
                    """,
                arguments: [
                    MeetingSpeakerRecord.NameSource.meet.rawValue,
                    MeetingSpeakerRecord.NameSource.person.rawValue,
                    MeetingSpeakerRecord.NameSource.accepted.rawValue,
                ])
        }
        struct Learned {
            var sum: [Double] = []
            var speech = 0.0

            mutating func add(_ unit: [Double], speech: Double) {
                if sum.isEmpty { sum = Array(repeating: 0, count: unit.count) }
                guard sum.count == unit.count else { return }
                for index in unit.indices { sum[index] += unit[index] * speech }
                self.speech += speech
            }
        }
        var given: [String: Learned] = [:]
        var all: [String: Learned] = [:]
        for row in rows {
            let name: String = row["name"]
            let speech: Double = row["speechSeconds"] ?? 0
            guard let data: Data = row["voice"], let voice = MeetingSpeakerRow.voice(data),
                let unit = Self.unit(voice), speech > 0
            else { continue }
            all[name, default: Learned()].add(unit, speech: speech)
            let source: String? = row["nameSource"]
            if source == MeetingSpeakerRecord.NameSource.person.rawValue
                || source == MeetingSpeakerRecord.NameSource.accepted.rawValue
            {
                given[name, default: Learned()].add(unit, speech: speech)
            }
        }
        return all.compactMap { name, learned -> Voiceprint? in
            let kept =
                given[name].flatMap { $0.speech >= Self.voiceprintSpeech ? $0 : nil } ?? learned
            guard kept.speech >= Self.voiceprintSpeech, let unit = Self.unit(kept.sum) else {
                return nil
            }
            return Voiceprint(name: name, embedding: unit.map(Float.init), speech: kept.speech)
        }
        .sorted { $0.name < $1.name }
    }

    static func unit<Value: BinaryFloatingPoint>(_ vector: [Value]) -> [Double]? {
        let length = vector.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
        guard length.isFinite, length > 0 else { return nil }
        return vector.map { Double($0) / length }
    }
}
