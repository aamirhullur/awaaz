import Foundation
import GRDB

/// What one named person sounds like, learned from the meetings that named their voice.
public struct Voiceprint: Sendable, Equatable {
    public let name: String
    /// The mean of their voices' unit embeddings, weighted by speech.
    public let embedding: [Float]
    /// Seconds of their speech it was learned from.
    public let speech: TimeInterval
}

extension TakeStore {
    // ADR 0007 D114
    /// The least speech a voiceprint is learned from; a shorter one is too noisy to name anyone by.
    public static let voiceprintSpeech: TimeInterval = 30

    // ADR 0007 D114
    /// One voiceprint per name, sorted by name: the stored voices the person gave that name, once they hold `voiceprintSpeech`, and until then those and the voices Meet gave it; a name with under `voiceprintSpeech` of speech has none.
    public func voiceprints() throws -> [Voiceprint] {
        let rows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT name, nameSource, voice, speechSeconds FROM meeting_speakers
                    WHERE voice IS NOT NULL AND name IS NOT NULL AND nameSource IN (?, ?)
                    ORDER BY name, id
                    """,
                arguments: [
                    MeetingSpeakerRecord.NameSource.meet.rawValue,
                    MeetingSpeakerRecord.NameSource.person.rawValue,
                ])
        }
        let voices = rows.compactMap { row -> HeardVoice? in
            let speech: Double = row["speechSeconds"] ?? 0
            guard let data: Data = row["voice"], let voice = MeetingSpeakerRow.voice(data),
                let unit = Self.unit(voice), speech > 0
            else { return nil }
            let person = MeetingSpeakerRecord.NameSource.person.rawValue
            return HeardVoice(
                name: row["name"], unit: unit, speech: speech,
                isGiven: row["nameSource"] as String == person)
        }
        return Dictionary(grouping: voices, by: \.name).compactMap { name, voices -> Voiceprint? in
            let given = Self.sameSize(voices.filter(\.isGiven))
            let isEnough = Self.speech(of: given) >= Self.voiceprintSpeech
            return Self.voiceprint(of: name, isEnough ? given : Self.sameSize(voices))
        }
        .sorted { $0.name < $1.name }
    }

    private struct HeardVoice {
        var name: String
        var unit: [Double]
        var speech: Double
        var isGiven: Bool
    }

    private static func sameSize(_ voices: [HeardVoice]) -> [HeardVoice] {
        voices.filter { $0.unit.count == voices[0].unit.count }
    }

    private static func speech(of voices: [HeardVoice]) -> Double {
        voices.reduce(0) { $0 + $1.speech }
    }

    private static func voiceprint(of name: String, _ voices: [HeardVoice]) -> Voiceprint? {
        let speech = Self.speech(of: voices)
        guard let first = voices.first, speech >= voiceprintSpeech else { return nil }
        var sum = Array(repeating: 0.0, count: first.unit.count)
        for voice in voices {
            for index in sum.indices { sum[index] += voice.unit[index] * voice.speech }
        }
        return unit(sum).map {
            Voiceprint(name: name, embedding: $0.map(Float.init), speech: speech)
        }
    }

    static func unit<Value: BinaryFloatingPoint>(_ vector: [Value]) -> [Double]? {
        let length = vector.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
        guard length.isFinite, length > 0 else { return nil }
        return vector.map { Double($0) / length }
    }
}
