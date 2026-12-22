import AVFoundation
import AwaazCore
import AwaazStore
import Foundation

// ADR 0013 D27
nonisolated struct E2EFixture: Sendable {
    struct App: Sendable, Equatable {
        let name: String
        let bundleID: String
    }

    static let notes = App(name: "Notes", bundleID: "com.apple.Notes")
    static let mail = App(name: "Mail", bundleID: "com.apple.mail")
    static let textEdit = App(name: "TextEdit", bundleID: "com.apple.TextEdit")
    static let messages = App(name: "Messages", bundleID: "com.apple.MobileSMS")
    // ADR 0011 D398
    static let longAppFlag = "--e2e-long-app"
    static let longMail = App(
        name: "Bramblewood Correspondence Studio", bundleID: "com.example.bramblewood")
    // ADR 0013 D455
    static let asksNamesFlag = "--e2e-asks-names"

    static let missedTodayID = UUID(uuidString: "E2E00000-0000-4000-8000-000000000004")!
    static let audioTakeID = UUID(uuidString: "E2E00000-0000-4000-8000-000000000006")!
    static let missedTodayText = "Paste this sentence back where it belongs."
    static let safari = App(name: "Safari", bundleID: "com.apple.Safari")
    static let faceTime = App(name: "FaceTime", bundleID: "com.apple.FaceTime")
    static let namedMeetingID = UUID(uuidString: "E2E00000-0000-4000-9000-000000000001")!
    static let unsortedMeetingID = UUID(uuidString: "E2E00000-0000-4000-9000-000000000002")!
    static let interruptedMeetingID = UUID(uuidString: "E2E00000-0000-4000-9000-000000000003")!
    static let askingMeetingID = UUID(uuidString: "E2E00000-0000-4000-9000-000000000004")!

    // ADR 0013 D28
    static let words = ["Parakeet", "SwiftUI"]
    static let learnedWordHeard = "swift you eye"
    static let typed = Replacement(spoken: "awaz", written: "awaaz")
    static let snippets = [
        Snippet(trigger: "my address", text: "12 Lantern Row, Brookfield"),
        Snippet(trigger: "sign off", text: "Best, Sam"),
    ]
    static let neverLearn = NeverLearnPair(heard: "their", written: "there")

    struct Learned: Sendable, Equatable {
        let replacement: Replacement
        let app: App
        let at: Date
    }

    let now: Date
    let calendar: Calendar
    let takes: [TakeRecord]
    let learned: [Learned]
    let learnedWord: Learned
    // ADR 0013 D325
    let meetings: [StoredMeeting]

    init(
        now: Date, calendar: Calendar = .current, mail: App = Self.mail, asksNames: Bool = false
    ) {
        self.now = now
        self.calendar = calendar
        let today = calendar.startOfDay(for: now)
        func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            let midnight = calendar.date(byAdding: .day, value: day, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: midnight)
                ?? midnight
        }
        func take(
            _ number: Int, _ start: Date, seconds: Int, _ app: App, landed: Bool, _ text: String,
            raw: String? = nil
        ) -> TakeRecord {
            let id = UUID(uuidString: String(format: "E2E00000-0000-4000-8000-%012d", number))!
            return TakeRecord(
                id: id, startedAt: start, durationMs: seconds * 1000, rawText: raw ?? text,
                finalText: text, mode: .dictate, appBundleID: app.bundleID, appName: app.name,
                windowTitle: nil,
                receipt: landed
                    ? Receipt(
                        appName: app.name, bundleID: app.bundleID, text: text,
                        insertedAt: start.addingTimeInterval(Double(seconds)))
                    : nil,
                levels: Self.levels(seconds: seconds, seed: number),
                microphone: "MacBook Pro Microphone",
                microphoneTransport: "builtIn")
        }
        takes = [
            take(
                1, at(0, 9, 12), seconds: 12, Self.notes, landed: true,
                "Remember to water the ferns before the weekend.",
                raw: "remember to water the ferns before the weekend"),
            take(
                2, at(0, 10, 47), seconds: 20, mail, landed: true,
                "Thanks for the notes, I will send the draft over by Friday afternoon."),
            take(
                3, at(0, 13, 5), seconds: 9, Self.notes, landed: true,
                "Buy oat milk, coffee beans and a new notebook."),
            take(4, at(0, 15, 30), seconds: 6, Self.textEdit, landed: false, Self.missedTodayText),
            take(
                5, at(0, 16, 2), seconds: 4, Self.messages, landed: true, "On my way, see you soon."
            ),
            take(
                6, at(0, 17, 45), seconds: 15, mail, landed: true,
                "Could we move the review to Thursday morning instead?"),
            take(
                7, at(-1, 11, 0), seconds: 10, Self.notes, landed: true,
                "The quarterly numbers look better than last time."),
            take(
                8, at(-1, 14, 20), seconds: 7, Self.messages, landed: false,
                "Running ten minutes late, start without me."),
            take(
                9, at(-3, 10, 15), seconds: 11, Self.textEdit, landed: true,
                "Draft the release notes for the next build."),
        ]
        learned = [
            Learned(
                replacement: Replacement(spoken: "get hub", written: "GitHub"), app: Self.notes,
                at: at(-3, 10, 20)),
            Learned(
                replacement: Replacement(spoken: "tide field", written: "Tidefield"),
                app: mail, at: at(0, 11, 0)),
            Learned(
                replacement: Replacement(spoken: "flicker pro", written: "Flickr Pro"),
                app: Self.notes, at: at(0, 13, 10)),
        ]
        learnedWord = Learned(
            replacement: Replacement(spoken: Self.learnedWordHeard, written: "SwiftUI"),
            app: Self.notes, at: at(-1, 16, 5))
        meetings =
            Self.meetings(at: at) + (asksNames ? [Self.askingMeeting(startedAt: at(0, 11, 0))] : [])
    }

    // ADR 0013 D455
    private static func askingMeeting(startedAt: Date) -> StoredMeeting {
        func speaker(
            _ label: Int, _ name: String? = nil,
            from source: MeetingSpeakerRecord.NameSource? = nil, voice: [Float]? = nil,
            clue: SpeakerClue? = nil
        ) -> MeetingSpeakerRecord {
            MeetingSpeakerRecord(
                id: UUID(uuidString: "E2E00000-0000-4000-9200-00000000000\(label)")!, label: label,
                name: name, nameSource: source, voice: voice, speech: voice == nil ? nil : 45,
                clue: clue)
        }
        let firstLine: Int64 = 1001
        let thanks = firstLine + Int64(askingTalk.count)
        let you = speaker(1, "You", from: .you)
        let lena = speaker(2, "Lena", from: .meet, voice: [1, 0, 0])
        let tom = speaker(
            3, voice: [0, 1, 0],
            clue: SpeakerClue(
                name: "Tom Becker", kind: .thanked, line: thanks, words: "Thanks, Tom"))
        let nadia = speaker(
            4, voice: [0, 0, 1],
            clue: SpeakerClue(
                name: "Nadia Ruiz", kind: .introduced, line: firstLine + 1, words: "Hi, I'm Nadia"))
        let voices = [lena, nadia, tom, you]
        let said =
            askingTalk.enumerated().map { index, text in (voices[index % voices.count], text) }
            + [(lena, "Thanks, Tom. That settles the order.")]
        let lines = said.enumerated().map { index, said in
            MeetingLineRecord(
                id: firstLine + Int64(index), track: said.0 == you ? .you : .call,
                speakerID: said.0.id, start: Double(index * 12 + 4), end: Double(index * 12 + 11),
                heard: said.1.lowercased(), text: said.1)
        }
        return StoredMeeting(
            meeting: MeetingRecord(
                id: askingMeetingID, startedAt: startedAt,
                endedAt: startedAt.addingTimeInterval(600), title: "Kestrel weekly sync",
                appBundleID: safari.bundleID, appName: safari.name, state: .ready,
                locale: "en_US"),
            speakers: [you, lena, tom, nadia], lines: lines, names: [], marks: [])
    }

    private static let askingTalk = [
        "Morning, everyone. Shall we start with the boxes?",
        "Hi, I'm Nadia. I pack the orders in the north shed.",
        "I drew three sizes, and the small one fits most orders.",
        "How many of the small ones do we need a week?",
        "About two hundred, going by last month.",
        "The shed has room for a month of them, flat.",
        "Then one delivery a month is enough.",
        "What about the tape?",
        "We changed the tape in spring, and nobody has complained.",
        "It holds, but it is loud to pull.",
        "There is a quiet kind for a little more.",
        "Let us try one roll of it.",
        "Good. Then the labels.",
        "The labels curl when the shed is cold.",
        "The printer has a setting for thicker paper.",
        "I can change that after the call.",
        "Please do, and tell the shed when it is done.",
        "We will save the old ones for returns.",
        "The return address changed too, so check that.",
        "I have the new one here.",
        "Then the last thing is who orders the boxes.",
        "It was always the shed before.",
        "I will order them today and send the bill round.",
    ]

    private static func meetings(at: (Int, Int, Int) -> Date) -> [StoredMeeting] {
        let you = MeetingSpeakerRecord(
            id: UUID(uuidString: "E2E00000-0000-4000-9100-000000000001")!, label: 1, name: "You",
            nameSource: .you)
        let priya = MeetingSpeakerRecord(
            id: UUID(uuidString: "E2E00000-0000-4000-9100-000000000002")!, label: 2,
            name: "Priya", nameSource: .meet)
        let third = MeetingSpeakerRecord(
            id: UUID(uuidString: "E2E00000-0000-4000-9100-000000000003")!, label: 3)
        var nextLine: Int64 = 0
        func line(
            _ track: MeetingLineRecord.Track, _ speaker: MeetingSpeakerRecord?, at start: Double,
            _ text: String
        ) -> MeetingLineRecord {
            nextLine += 1
            let seconds = Double(text.split(separator: " ").count) * 0.4
            return MeetingLineRecord(
                id: nextLine, track: track, speakerID: speaker?.id, start: start,
                end: start + seconds, heard: text.lowercased(), text: text)
        }
        func stretch(
            _ track: MeetingLineRecord.Track, from start: Double, _ texts: [String]
        ) -> [MeetingLineRecord] {
            var start = start
            return texts.map { text in
                let said = line(track, nil, at: start, text)
                start = said.end + 0.5
                return said
            }
        }
        let named = StoredMeeting(
            meeting: MeetingRecord(
                id: namedMeetingID, startedAt: at(0, 14, 0), endedAt: at(0, 14, 24),
                appBundleID: safari.bundleID, appName: safari.name, state: .ready,
                locale: "en_US"),
            speakers: [you, priya, third],
            lines: [
                line(.you, you, at: 4, "Hi both, can you hear me all right?"),
                line(.call, priya, at: 8, "Loud and clear. Shall we start with the release date?"),
                line(.you, you, at: 72, "Yes. I think we can ship the beta on the twentieth."),
                line(.you, you, at: 80, "The installer still needs signing, though."),
                line(.call, third, at: 206, "I can take the signing work this week."),
                line(.call, priya, at: 331, "Great. Then the twentieth it is."),
                line(.call, third, at: 756, "Should we send the notes to the whole team?"),
                line(.you, you, at: 1420, "Yes, I will write them up after this call."),
            ],
            names: [MeetingName(name: "Priya", source: .meet)], marks: [], bookmarks: [207])
        let unsorted = StoredMeeting(
            meeting: MeetingRecord(
                id: unsortedMeetingID, startedAt: at(-1, 10, 30), endedAt: at(-1, 10, 38),
                appBundleID: faceTime.bundleID, appName: faceTime.name, state: .ready,
                locale: "en_US"),
            speakers: [],
            lines: [
                line(.call, nil, at: 3, "Morning! Did the parcel arrive?"),
                line(.you, nil, at: 6, "It did, thank you. The lamp is lovely."),
                line(.call, nil, at: 11, "Good. Does dinner on Saturday still work?"),
                line(.you, nil, at: 15, "Saturday works. Seven o'clock?"),
            ]
                + stretch(
                    .call, from: 18,
                    [
                        "Seven is perfect, your father likes to eat early anyway.",
                        "He has talked about the new grill all week.",
                        "So we will cook outside if the weather holds.",
                        "If it rains we can move everything into the kitchen.",
                        "Your aunt is coming too, with the cousins.",
                        "That makes nine of us, so we need the big table.",
                        "Could you bring the folding chairs from the garage?",
                        "The key is under the blue pot by the back door.",
                        "And the street is closed on Saturday",
                        "for the market, so park by the library instead,",
                        "it is a short walk from there.",
                        "Oh, and bring a coat, it gets cold in the garden.",
                        "Last time everyone was shivering by nine.",
                    ])
                + stretch(
                    .call, from: 74,
                    [
                        "Now, what was I going to ask you?",
                        "Oh yes, dessert.",
                        "Could you make the lemon tart again?",
                    ])
                + [
                    line(.you, nil, at: 83, "Of course. I will bring the tart and the chairs."),
                    line(.call, nil, at: 470, "Lovely. See you on Saturday, then."),
                ],
            names: [], marks: [])
        let interrupted = StoredMeeting(
            meeting: MeetingRecord(
                id: interruptedMeetingID, startedAt: at(-3, 16, 0), appBundleID: safari.bundleID,
                appName: safari.name, state: .interrupted, locale: "en_US"),
            speakers: [],
            lines: [
                line(.call, nil, at: 5, "Let us go through the budget line by line."),
                line(.you, nil, at: 160, "The travel line looks high to me."),
                line(.call, nil, at: 310, "Agreed, we can cut it by a third."),
            ],
            names: [], marks: [])
        return [named, unsorted, interrupted]
    }

    var todayTakes: [TakeRecord] {
        takes.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var todayWords: Int {
        todayTakes.reduce(0) { $0 + $1.finalText.split(whereSeparator: \.isWhitespace).count }
    }

    var learnedToday: [Learned] {
        learned.filter { calendar.isDate($0.at, inSameDayAs: now) }
    }

    var weekTakes: [TakeRecord] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return takes.filter { $0.startedAt >= week.start && $0.startedAt < week.end }
    }

    func seed(into store: TakeStore, scratch: URL) throws {
        let audio = try? Self.audio(in: scratch)
        for take in takes {
            try store.save(take, audioData: take.id == Self.audioTakeID ? audio : nil)
        }
        for word in Self.words.dropLast() {
            try store.addWord(word, at: now)
        }
        try store.learnWord(
            learnedWord.replacement.written, heard: learnedWord.replacement.spoken,
            appBundleID: learnedWord.app.bundleID, appName: learnedWord.app.name,
            at: learnedWord.at)
        try store.setReplacement(Self.typed, at: now)
        for learned in learned {
            try store.learnReplacement(
                learned.replacement, appBundleID: learned.app.bundleID, appName: learned.app.name,
                at: learned.at)
        }
        for snippet in Self.snippets {
            try store.setSnippet(snippet)
        }
        try store.addNeverLearn(Self.neverLearn)
        for meeting in meetings {
            try store.restore(meeting)
        }
    }

    static func seedDefaults(_ defaults: UserDefaults) {
        defaults.set(true, forKey: SettingsKey.onboardingCompleted)
        defaults.set(Page.today.rawValue, forKey: SettingsKey.page)
        defaults.set(true, forKey: SettingsKey.showsInDock)
        defaults.set(true, forKey: SettingsKey.showsInMenuBar)
        defaults.set(true, forKey: SettingsKey.legacyRecordingsSwept)
    }

    static func levels(seconds: Int, seed: Int) -> [UInt8] {
        (0..<(seconds * 1000 / 80)).map { index in
            UInt8((index * 37 + seed * 53) % 170 + 40)
        }
    }

    static func audio(in scratch: URL) throws -> Data {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let url = scratch.appending(path: "fixture.m4a")
        try? FileManager.default.removeItem(at: url)
        let rate = 16_000.0
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
        ]
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate))
        else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = buffer.frameCapacity
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<Int(buffer.frameLength) {
                samples[index] = Float(sin(Double(index) * 2 * .pi * 440 / rate) * 0.05)
            }
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            try file.write(from: buffer)
        }
        defer { try? FileManager.default.removeItem(at: url) }
        return try Data(contentsOf: url)
    }
}
