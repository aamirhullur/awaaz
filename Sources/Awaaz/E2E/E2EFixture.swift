import AVFoundation
import AwaazCore
import AwaazStore
import Foundation

/// The data an E2E run starts with, laid out around one moment so the app that seeds it and the
/// test that checks it compute the same thing: takes today and on two earlier days in four apps,
/// one of today's that did not land and one with audio, learned and typed replacements, words,
/// snippets, a never learn pair and an added app profile. Today's takes sit at fixed clock
/// times, so screenshots of the same day look the same whatever time the run starts.
nonisolated struct E2EFixture: Sendable {
    /// One app the takes went to.
    struct App: Sendable, Equatable {
        let name: String
        let bundleID: String
    }

    static let notes = App(name: "Notes", bundleID: "com.apple.Notes")
    static let mail = App(name: "Mail", bundleID: "com.apple.mail")
    static let textEdit = App(name: "TextEdit", bundleID: "com.apple.TextEdit")
    static let messages = App(name: "Messages", bundleID: "com.apple.MobileSMS")

    /// The take of today's that did not land, the one Paste again is tried on.
    static let missedTodayID = UUID(uuidString: "E2E00000-0000-4000-8000-000000000004")!
    /// Today's take that carries audio, for the replay control.
    static let audioTakeID = UUID(uuidString: "E2E00000-0000-4000-8000-000000000006")!
    /// The text of the take that did not land.
    static let missedTodayText = "Paste this sentence back where it belongs."

    /// The words the dictionary has as words: the first typed, the last added by a fix.
    static let words = ["Parakeet", "SwiftUI"]
    /// What the engine heard where the fix wrote the last word.
    static let learnedWordHeard = "swift you eye"
    /// The replacement the person typed.
    static let typed = Replacement(spoken: "awaz", written: "awaaz")
    /// The snippets.
    static let snippets = [
        Snippet(trigger: "my address", text: "1 Infinite Loop, Cupertino"),
        Snippet(trigger: "sign off", text: "Best, Sam"),
    ]
    /// The pair learning never makes again.
    static let neverLearn = NeverLearnPair(heard: "their", written: "there")
    /// The profile added for TextEdit, beside the built-in ones.
    static let textEditProfile = AppProfile(
        id: "textedit", name: "TextEdit", bundleIDs: [textEdit.bundleID], tone: .casual,
        allowsLists: true, rewriteLevel: .light)

    /// A learned replacement and when and where it was learned.
    struct Learned: Sendable, Equatable {
        let replacement: Replacement
        let app: App
        let at: Date
    }

    let now: Date
    let calendar: Calendar
    let takes: [TakeRecord]
    let learned: [Learned]
    /// When and where a fix added the last of `words`.
    let learnedWord: Learned

    init(now: Date, calendar: Calendar = .current) {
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
                2, at(0, 10, 47), seconds: 20, Self.mail, landed: true,
                "Thanks for the notes, I will send the draft over by Friday afternoon."),
            take(
                3, at(0, 13, 5), seconds: 9, Self.notes, landed: true,
                "Buy oat milk, coffee beans and a new notebook."),
            take(4, at(0, 15, 30), seconds: 6, Self.textEdit, landed: false, Self.missedTodayText),
            take(
                5, at(0, 16, 2), seconds: 4, Self.messages, landed: true, "On my way, see you soon."
            ),
            take(
                6, at(0, 17, 45), seconds: 15, Self.mail, landed: true,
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
                replacement: Replacement(spoken: "tail scale", written: "Tailscale"),
                app: Self.mail, at: at(0, 11, 0)),
            Learned(
                replacement: Replacement(spoken: "flicker pro", written: "Flickr Pro"),
                app: Self.notes, at: at(0, 13, 10)),
        ]
        learnedWord = Learned(
            replacement: Replacement(spoken: Self.learnedWordHeard, written: "SwiftUI"),
            app: Self.notes, at: at(-1, 16, 5))
    }

    /// The fixture's takes that started today, newest first, as the Today page lists them.
    var todayTakes: [TakeRecord] {
        takes.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// The words of today's takes, as the headline counts them.
    var todayWords: Int {
        todayTakes.reduce(0) { $0 + $1.finalText.split(whereSeparator: \.isWhitespace).count }
    }

    /// The learned replacements made today, as Today's Learned on its own lists them.
    var learnedToday: [Learned] {
        learned.filter { calendar.isDate($0.at, inSameDayAs: now) }
    }

    /// The fixture's takes in the calendar week of `now`.
    var weekTakes: [TakeRecord] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return takes.filter { $0.startedAt >= week.start && $0.startedAt < week.end }
    }

    /// Writes every take, the dictionary and the profile into `store`, with audio for one take
    /// made in `scratch`.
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
        try store.saveProfile(Self.textEditProfile)
    }

    /// The settings a fresh E2E run starts with: past the first launch window, on Today, with
    /// the Dock and menu bar icons on.
    static func seedDefaults(_ defaults: UserDefaults) {
        defaults.set(true, forKey: SettingsKey.onboardingCompleted)
        defaults.set(Page.today.rawValue, forKey: SettingsKey.page)
        defaults.set(true, forKey: SettingsKey.showsInDock)
        defaults.set(true, forKey: SettingsKey.showsInMenuBar)
        defaults.set(true, forKey: SettingsKey.legacyRecordingsSwept)
    }

    /// A level trace that looks like speech: one byte per 80 ms, the same for the same seed.
    static func levels(seconds: Int, seed: Int) -> [UInt8] {
        (0..<(seconds * 1000 / 80)).map { index in
            UInt8((index * 37 + seed * 53) % 170 + 40)
        }
    }

    /// One second of a quiet tone as AAC in an m4a, read back as bytes.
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
