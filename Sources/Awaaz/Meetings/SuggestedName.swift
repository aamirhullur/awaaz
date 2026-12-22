import AwaazMeetings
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
        let held = Self.held(in: conversation)
        let others = voiceprints?.filter { isFree($0.name, beside: held) }
        var names: [UUID: SuggestedName] = [:]
        for speaker in conversation.transcript.speakers where speaker.name == nil {
            let said = speaker.clue.flatMap { SuggestedName($0, in: conversation) }
            let name =
                isJudged(speaker)
                ? (said == nil ? voiceprints : others).flatMap {
                    SuggestedName(speaker, said: said, against: $0)
                } : said
            if let name, isFree(name.name, beside: held) { names[speaker.id] = name }
        }
        let talked = names.filter { $0.value.reason != .soundsLike }
        return names.filter { voice, name in
            !talked.contains {
                $0.key != voice && InviteList.isSamePerson($0.value.name, name.name)
            }
        }
    }

    static func stillAsked(
        _ shown: [UUID: SuggestedName], in conversation: MeetingConversation
    ) -> [UUID: SuggestedName] {
        let held = Self.held(in: conversation)
        var names: [UUID: SuggestedName] = [:]
        for speaker in conversation.transcript.speakers where speaker.name == nil {
            guard let name = shown[speaker.id], isFree(name.name, beside: held) else { continue }
            let said = speaker.clue.flatMap { SuggestedName($0, in: conversation) }
            let reason = name.reason == .soundsLike ? name.reason : said?.reason
            names[speaker.id] = reason.map { SuggestedName(name: name.name, reason: $0) }
        }
        return names
    }

    private static func held(in conversation: MeetingConversation) -> [String] {
        conversation.transcript.speakers.filter { $0.nameSource != .you }.compactMap(\.name)
    }

    private static func isFree(_ name: String, beside held: [String]) -> Bool {
        !held.contains { InviteList.isSamePerson($0, name) }
    }

    private init?(_ clue: SpeakerClue, in conversation: MeetingConversation) {
        let name = MeetingsModel.speakerName(clue.name)
        let words = clue.words.trimmingCharacters(in: ["."])
        guard !name.isEmpty, let turn = conversation.turn(holding: clue.line),
            turn.lines.contains(where: { $0.id == clue.line && $0.text.contains(words) }),
            clue.kind != .last || !Self.isCorrected(conversation)
        else { return nil }
        self.init(name: name, reason: .said(clue, by: turn.speaker))
    }

    private static func isCorrected(_ conversation: MeetingConversation) -> Bool {
        conversation.transcript.speakers.contains {
            $0.nameSource == .person && $0.id != conversation.you
        }
    }

    private init?(
        _ speaker: MeetingSpeakerRecord, said: SuggestedName?, against voiceprints: [Voiceprint]
    ) {
        guard let voice = speaker.voice, let speech = speaker.speech else { return nil }
        switch VoiceprintMatch.match(voice, speech: speech, against: voiceprints.map(\.embedding)) {
        case .named(let index), .ask(let index, _):
            let name = voiceprints[index].name
            if let said, !InviteList.isSamePerson(said.name, name) { return nil }
            self.init(name: name, reason: said?.reason ?? .soundsLike)
        case .unknown, .tooLittleSpeech:
            guard let said,
                !voiceprints.contains(where: { InviteList.isSamePerson($0.name, said.name) })
            else { return nil }
            self = said
        }
    }
}
