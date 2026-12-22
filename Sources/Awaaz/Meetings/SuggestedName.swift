import AwaazSpeakers
import AwaazStore
import Foundation

// ADR 0011 D421
nonisolated struct SuggestedName: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case soundsLike
        case said(SpeakerClue, by: String)
    }

    let name: String
    let reason: Reason

    var why: String {
        guard case .said(let clue, let speaker) = reason else {
            return "This voice sounds like \(name)."
        }
        let words = "\"\(clue.words)\""
        return switch clue.kind {
        case .introduced: "This voice said \(words)."
        case .asked: "\(speaker) said \(words) and this voice answered."
        case .greeted: "\(speaker) said \(words) right before this voice."
        case .thanked: "\(speaker) said \(words) right after this voice."
        case .last: "Everyone else invited is matched to a voice, so this may be \(name)."
        }
    }

    var words: String? {
        guard case .said(let clue, _) = reason, clue.kind != .last else { return nil }
        return clue.words
    }

    var line: Int64? {
        guard case .said(let clue, _) = reason, clue.kind != .last else { return nil }
        return clue.line
    }

    func isFree(beside names: [String]) -> Bool {
        switch reason {
        case .soundsLike: !names.contains(name)
        case .said: !names.contains { Self.isSamePerson($0, name) }
        }
    }

    // ADR 0011 D422
    static func isSamePerson(_ one: String, _ other: String) -> Bool {
        let names = [one, other].map { name in
            name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: \.isWhitespace)
        }
        return names.allSatisfy { !$0.isEmpty }
            && (names[0].starts(with: names[1]) || names[1].starts(with: names[0]))
    }
}

// ADR 0011 D422
nonisolated extension SuggestedName {
    static func isJudged(_ speaker: MeetingSpeakerRecord) -> Bool {
        speaker.name == nil && speaker.voice != nil
            && (speaker.speech ?? 0) >= VoiceprintMatch.leastSpeech
    }

    static func names(
        for conversation: MeetingConversation, voiceprints: [Voiceprint]?
    ) -> [UUID: SuggestedName] {
        let speakers = conversation.transcript.speakers
        let held = speakers.compactMap(\.name)
        var names: [UUID: SuggestedName] = [:]
        for speaker in speakers where speaker.name == nil {
            let said = speaker.clue.flatMap { SuggestedName($0, in: conversation) }
            let name =
                isJudged(speaker)
                ? voiceprints.flatMap { SuggestedName(speaker, said: said, against: $0) } : said
            if let name, name.isFree(beside: held) { names[speaker.id] = name }
        }
        return names
    }

    private init?(_ clue: SpeakerClue, in conversation: MeetingConversation) {
        let name = MeetingsModel.speakerName(clue.name)
        guard !name.isEmpty, let turn = conversation.turn(holding: clue.line),
            turn.lines.contains(where: { $0.id == clue.line && $0.text.contains(clue.words) })
        else { return nil }
        self.init(name: name, reason: .said(clue, by: turn.speaker))
    }

    private init?(
        _ speaker: MeetingSpeakerRecord, said: SuggestedName?, against voiceprints: [Voiceprint]
    ) {
        guard let voice = speaker.voice, let speech = speaker.speech else { return nil }
        switch VoiceprintMatch.match(voice, speech: speech, against: voiceprints.map(\.embedding)) {
        case .named(let index), .ask(let index, _):
            let name = voiceprints[index].name
            if let said, !Self.isSamePerson(said.name, name) { return nil }
            self.init(name: name, reason: said?.reason ?? .soundsLike)
        case .unknown, .tooLittleSpeech:
            guard let said,
                !voiceprints.contains(where: { Self.isSamePerson($0.name, said.name) })
            else { return nil }
            self = said
        }
    }
}
