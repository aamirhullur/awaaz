import AwaazCore
import AwaazSpeakers
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazMeetings
@testable import AwaazStore
@testable import AwaazWriting

// ADR 0013 D298
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct ScalingBenchmark {
    struct Row {
        let name: String
        let sizes: [Int]
        let make: (Int) -> () -> Any
    }

    static let clock = ContinuousClock()
    static let budget = Duration.milliseconds(300)

    static func ms(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    @inline(never) static func keep(_ value: Any) { withExtendedLifetime(value) {} }

    static func times(_ body: () -> Any) -> [Double] {
        keep(body())
        var times: [Double] = []
        var spent = Duration.zero
        while times.count < 3 || (spent < budget && times.count < 200) {
            let took = clock.measure { keep(body()) }
            times.append(ms(took))
            spent += took
        }
        return times.sorted()
    }

    static func run(_ row: Row) {
        var last: Double?
        for size in row.sizes {
            let times = times(row.make(size))
            let median = times[times.count / 2]
            let growth = last.map { String(format: " x%.1f", median / max($0, 1e-6)) } ?? ""
            print(
                "BENCH \(row.name) | n=\(size) | median "
                    + String(format: "%.3f ms max %.3f ms", median, times[times.count - 1])
                    + growth + " | \(times.count) runs")
            last = median
        }
    }

    struct Dice {
        var state: UInt64
        mutating func roll(_ sides: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(sides))
        }
    }

    static let common = [
        "the", "plan", "is", "to", "move", "this", "over", "and", "then", "we", "can", "look",
        "at", "what", "it", "does", "when", "people", "ask", "for", "a", "change", "in", "that",
        "part", "of", "work", "before", "next", "week",
    ]

    static func coined(_ index: Int) -> String {
        let heads = ["bra", "cul", "dro", "fen", "gri", "hol", "jun", "kel", "lum", "mor", "nim"]
        let middles = ["da", "ve", "ri", "lo", "tu", "za", "pe"]
        let tails = ["ndix", "rmok", "stuv", "lq", "xter", "vand", "phim", "gort", "bleck"]
        let head = heads[index % heads.count]
        let middle = middles[(index / heads.count) % middles.count]
        let tail = tails[(index / (heads.count * middles.count)) % tails.count]
        return (head + middle + tail).capitalized
    }

    static func words(_ count: Int, seed: UInt64 = 7) -> [String] {
        var dice = Dice(state: seed)
        return (0..<count).map { _ in common[dice.roll(common.count)] }
    }

    static func prose(_ count: Int, seed: UInt64 = 7) -> String {
        words(count, seed: seed).enumerated().map { index, word in
            index % 12 == 11 ? word + "." : index % 12 == 0 ? word.capitalized : word
        }.joined(separator: " ")
    }

    static func repeated(_ part: String, words count: Int) -> String {
        let each = part.split(separator: " ").count
        return Array(repeating: part, count: max(1, count / each)).joined(separator: " ")
    }

    static let takeSizes = [190, 375, 750, 1500]

    static func rewritten(_ text: String) -> String {
        text.split(separator: " ").enumerated().map { index, word in
            index % 20 == 10 ? coined(index) : String(word)
        }.joined(separator: " ")
    }

    @Test func textOfOneTake() {
        let locale = Locale(identifier: "en_US")
        func list(_ name: String, _ make: @escaping (Int) -> String) -> Row {
            Row(name: "SpokenLists.laidOut, \(name)", sizes: Self.takeSizes) { size in
                let text = ShapedText(heard: make(size))
                return { SpokenLists.laidOut(text, mode: .dictate, locale: locale) as Any }
            }
        }
        func rules(_ count: Int) -> Shaper {
            Shaper(
                replacements: (0..<count).map {
                    Replacement(spoken: Self.coined($0) + " part", written: Self.coined($0 + 1))
                }, snippets: [])
        }
        let rows = [
            Row(name: "WordChanges, 1 word in 20 changed", sizes: [40] + Self.takeSizes) { size in
                let said = Self.prose(size)
                let written = Self.rewritten(said)
                return { WordChanges(said: said, written: written) }
            },
            Row(name: "WordChanges, nothing changed", sizes: [40] + Self.takeSizes) { size in
                let said = Self.prose(size)
                return { WordChanges(said: said, written: said) }
            },
            Row(name: "WordChanges candidate, 1 in 20 changed", sizes: [40] + Self.takeSizes) {
                size in
                let said = Self.prose(size)
                let written = Self.rewritten(said)
                return { Self.quickSegments(said: said, written: written) }
            },
            list("prose") { Self.prose($0) },
            list("no punctuation, a number every third word") { size in
                Self.repeated("then one moves on two and three looks at four", words: size)
            },
            list("one repeated") { Self.repeated("one", words: $0) },
            list("number one, number two") { size in
                (0..<(size / 8)).map { "Number \($0 % 9 + 1), look at the plan for this week." }
                    .joined(separator: " ")
            },
            Row(name: "SpokenCleanup, prose", sizes: Self.takeSizes) { size in
                let text = ShapedText(heard: Self.prose(size))
                return { SpokenCleanup.apply(text) }
            },
            Row(name: "SpokenCleanup, every word doubled", sizes: Self.takeSizes) { size in
                let text = ShapedText(
                    heard: Self.words(size / 2).map { "\($0) \($0)" }.joined(separator: " "))
                return { SpokenCleanup.apply(text) }
            },
            Row(name: "SpokenCleanup, very repeated", sizes: Self.takeSizes) { size in
                let text = ShapedText(heard: Self.repeated("very", words: size))
                return { SpokenCleanup.apply(text) }
            },
            Row(name: "SpokenCommands, prose", sizes: Self.takeSizes) { size in
                let text = ShapedText(heard: Self.prose(size))
                return { SpokenCommands.apply(text) }
            },
            Row(name: "SpokenCommands, new line repeated", sizes: Self.takeSizes) { size in
                let text = ShapedText(heard: Self.repeated("plan new line", words: size))
                return { SpokenCommands.apply(text) }
            },
            Row(name: "Shaper, 1500 words, n rules", sizes: [50, 100, 200, 400]) { size in
                let shaper = rules(size)
                let text = ShapedText(heard: Self.prose(1500))
                return { shaper.shape(text, mode: .dictate) }
            },
            Row(name: "Shaper, n words, 200 rules", sizes: Self.takeSizes) { size in
                let shaper = rules(200)
                let text = ShapedText(heard: Self.prose(size))
                return { shaper.shape(text, mode: .dictate) }
            },
            Row(name: "DictionaryMatcher built, n words", sizes: [50, 100, 200, 400]) { size in
                let words = (0..<size).map(Self.coined)
                return { DictionaryMatcher(words: words, replacements: []) }
            },
            Row(name: "DictionaryMatcher corrects 1500 words, n known", sizes: [50, 100, 200, 400])
            { size in
                let matcher = DictionaryMatcher(
                    words: (0..<size).map(Self.coined), replacements: [])
                let text = ShapedText(heard: Self.rewritten(Self.prose(1500)))
                return { matcher.correct(text) }
            },
            Row(name: "FixAlignment.hunks, first and last word fixed", sizes: Self.takeSizes) {
                size in
                let before = Self.words(size)
                var after = before
                after[0] = "xa"
                after[size - 1] = "xb"
                return { FixAlignment.hunks(before, after) as Any }
            },
        ]
        rows.forEach(Self.run)
    }

    @Test func theCandidateChangesNothing() {
        var dice = Dice(state: 3)
        let letters = ["a", "b", "C", "c", "d.", "e,"]
        for _ in 0..<4000 {
            let sides = (0..<2).map { _ in
                (0..<dice.roll(14)).map { _ in letters[dice.roll(letters.count)] }
                    .joined(separator: " ")
            }
            #expect(
                Self.quickSegments(said: sides[0], written: sides[1])
                    == WordChanges(said: sides[0], written: sides[1]).segments)
        }
    }

    static func quickSegments(said: String, written: String) -> [WordChanges.Segment] {
        let said = WordChanges.tokens(in: said)
        let written = WordChanges.tokens(in: written)
        var numbers: [String: Int32] = [:]
        func numbered(_ tokens: [WordChanges.Token]) -> [Int32] {
            tokens.map { token in
                let next = Int32(numbers.count)
                let key = token.text.lowercased()
                if let known = numbers[key] { return known }
                numbers[key] = next
                return next
            }
        }
        let one = numbered(said)
        let other = numbered(written)
        var start = 0
        while start < one.count, start < other.count, one[start] == other[start] { start += 1 }
        let width = other.count - start + 1
        var lengths = [Int32](repeating: 0, count: (one.count - start + 1) * width)
        lengths.withUnsafeMutableBufferPointer { lengths in
            for i in stride(from: one.count - start - 1, through: 0, by: -1) {
                for j in stride(from: width - 2, through: 0, by: -1) {
                    let place = i * width + j
                    lengths[place] =
                        one[start + i] == other[start + j]
                        ? lengths[place + width + 1] + 1
                        : max(lengths[place + width], lengths[place + 1])
                }
            }
        }
        var segments: [WordChanges.Segment] = []
        var kind: WordChanges.Segment.Kind?
        var text = ""
        var spaced = false
        func close() {
            guard let kind else { return }
            segments.append(WordChanges.Segment(kind: kind, text: text, spaced: spaced))
        }
        func add(_ next: WordChanges.Segment.Kind, _ token: WordChanges.Token) {
            if next == kind {
                if token.spaced { text += " " }
                text += token.text
            } else {
                close()
                kind = next
                text = token.text
                spaced = token.spaced
            }
        }
        for index in 0..<start { add(.kept, written[index]) }
        var i = start
        var j = start
        while i < one.count || j < other.count {
            let place = (i - start) * width + j - start
            if i < one.count, j < other.count, one[i] == other[j] {
                add(.kept, written[j])
                i += 1
                j += 1
            } else if j == other.count
                || (i < one.count && lengths[place + width] >= lengths[place + 1])
            {
                add(.removed, said[i])
                i += 1
            } else {
                add(.added, written[j])
                j += 1
            }
        }
        close()
        return segments
    }

    static func transcripts(_ count: Int) -> [HeardTranscript] {
        (0..<count).map { index in
            HeardTranscript(
                takeID: UUID(), startedAt: Date(timeIntervalSinceReferenceDate: Double(index)),
                text: prose(40, seed: UInt64(index + 1)) + (index % 5000 == 0 ? " keldrin" : ""))
        }
    }

    static func mayHold(_ text: String, _ word: [UInt8]) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            guard bytes.count >= word.count else { return false }
            for start in 0...(bytes.count - word.count) where bytes[start] | 0x20 == word[0] {
                var at = 1
                while at < word.count, bytes[start + at] | 0x20 == word[at] { at += 1 }
                if at == word.count { return true }
            }
            return false
        }
    }

    @Test func learning() {
        let sizes = [5_000, 10_000, 20_000, 40_000]
        let rule = Shaper(
            replacements: [Replacement(spoken: "keldrin", written: "Keldrun")], snippets: [])
        let pasted = "please ask keldrin about the plan for next week and then move on"
        let fix = ObservedFix(
            before: pasted, after: pasted.replacing("keldrin", with: "Keldrun"),
            shaped: ShapedText(heard: pasted), takeID: UUID(), locale: Locale(identifier: "en_US"))
        let learner = FixLearner(spellChecker: KnowingSpellChecker())
        print(
            "BENCH learning decides: \(learner.decide(fix, knowing: FixKnowledge(transcripts: Self.transcripts(100))).map(\.decision))"
        )
        let rows = [
            Row(name: "FixLearner.decide, n stored takes of 40 words", sizes: sizes) { size in
                let knowledge = FixKnowledge(transcripts: Self.transcripts(size))
                return { learner.decide(fix, knowing: knowledge) }
            },
            Row(name: "FixLearner replay candidate, first word looked for", sizes: sizes) { size in
                let transcripts = Self.transcripts(size)
                let word = Array("keldrin".utf8)
                return {
                    transcripts.filter {
                        Self.mayHold($0.text, word) && rule.expand($0.text) != $0.text
                    }.count
                }
            },
        ]
        rows.forEach(Self.run)
        let takes = Self.transcripts(20_000)
        let word = Array("keldrin".utf8)
        #expect(
            takes.filter { rule.expand($0.text) != $0.text }
                == takes.filter {
                    Self.mayHold($0.text, word) && rule.expand($0.text) != $0.text
                })
    }

    @Test @MainActor func history() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-scaling-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let now = AppClock.now
        var saved = 0
        func fill(to count: Int) throws {
            while saved < count {
                let text = Self.prose(40, seed: UInt64(saved + 1))
                let start = now.addingTimeInterval(-Double(saved) * 864)
                try store.save(
                    TakeRecord(
                        startedAt: start, durationMs: 15_000, rawText: text.lowercased(),
                        finalText: text, mode: .dictate, appBundleID: "com.example.editor",
                        appName: "Editor",
                        receipt: Receipt(
                            appName: "Editor", bundleID: "com.example.editor", text: text,
                            insertedAt: start), levels: Array(repeating: 9, count: 180)),
                    audioData: nil)
                saved += 1
            }
        }
        for size in [2_500, 5_000, 10_000, 20_000, 40_000] {
            try fill(to: size)
            let model = HistoryModel()
            model.store = store
            let week = now.addingTimeInterval(-7 * 86_400)
            Self.run(
                Row(name: "history.reload at a take's end", sizes: [size]) { _ in { model.reload() }
                })
            Self.run(
                Row(name: "store.stats for a week", sizes: [size]) { _ in
                    { (try? store.stats(from: week, to: now)) as Any }
                })
            Self.run(
                Row(name: "store.heardTranscripts", sizes: [size]) { _ in
                    { (try? store.heardTranscripts()) as Any }
                })
        }
        for deep in [400, 800, 1_600, 3_200, 6_400, 12_800, 38_000] {
            let model = HistoryModel()
            model.store = store
            model.show(day: now.addingTimeInterval(-Double(deep) * 864), scroll: true)
            let read = {
                (try? store.takes(since: now.addingTimeInterval(-Double(deep) * 864))) as Any
            }
            Self.run(
                Row(
                    name: "history.reload after going back, rows \(model.rows.count)", sizes: [deep]
                ) {
                    _ in { model.reload() }
                })
            Self.run(Row(name: "of it the store's read", sizes: [deep]) { _ in read })
        }
        let paged = HistoryModel()
        paged.store = store
        for page in 1...16 {
            let took = Self.ms(Self.clock.measure { paged.loadOlder() })
            guard [1, 2, 4, 8, 16].contains(page) else { continue }
            print(
                "BENCH history.loadOlder, page \(page), rows \(paged.rows.count) | "
                    + String(format: "%.1f ms", took))
        }
    }

    static let callStart = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static func signals(_ turns: Int, openMicrophone: Bool) -> MeetSignals {
        var signals = MeetSignals()
        var dice = Dice(state: 11)
        var at = 0.0
        for index in 0..<turns {
            let name =
                openMicrophone && index % 2 == 0
                ? coined(0) : coined(1 + dice.roll(8)) + " " + coined(20 + index % 8)
            let start = callStart.addingTimeInterval(at)
            signals.speaking(name, at: start)
            if index < turns - 1 {
                signals.stopped(name, at: start.addingTimeInterval(openMicrophone ? 4 : 2.5))
            }
            at += 3
        }
        return signals
    }

    static func excerpt(_ lines: Int, every seconds: Double) -> MeetingExcerpt {
        var excerpt = MeetingExcerpt()
        excerpt.add(
            (0..<lines).map { index in
                let start = Double(index) * seconds
                return HeardLine(
                    track: index % 5 == 0 ? .you : .call, start: start, end: start + 4, words: [],
                    text: prose(14, seed: UInt64(index + 1)), level: 0.3)
            })
        return excerpt
    }

    @Test @MainActor func aCallAsItRuns() {
        func naming(_ name: String, openMicrophone: Bool) -> Row {
            Row(name: name, sizes: [300, 600, 1_200, 2_400, 4_800, 19_000]) { turns in
                let signals = Self.signals(turns, openMicrophone: openMicrophone)
                let excerpt = Self.excerpt(turns * 3 / 5, every: 5)
                let now = Self.callStart.addingTimeInterval(Double(turns) * 3)
                return {
                    var named = excerpt
                    return named.name(by: MeetMarks(signals, since: Self.callStart, now: now))
                }
            }
        }
        let lines = [500, 1_000, 2_000, 4_000]
        let rows = [
            naming("live Meet names, one signal, n turns", openMicrophone: false),
            naming("live Meet names, one signal, n turns, open mic", openMicrophone: true),
            Row(name: "MeetMarks built, n turns", sizes: [300, 600, 1_200, 2_400, 4_800]) { turns in
                let signals = Self.signals(turns, openMicrophone: false)
                let now = Self.callStart.addingTimeInterval(Double(turns) * 3)
                return { MeetMarks(signals, since: Self.callStart, now: now) }
            },
            Row(name: "MeetingExcerpt adds a line, n rows", sizes: lines) { size in
                let excerpt = Self.excerpt(size, every: 5)
                let line = HeardLine(
                    track: .call, start: Double(size) * 5, end: Double(size) * 5 + 3, words: [],
                    text: "one more line", level: 0.3, phrase: 9)
                return {
                    var more = excerpt
                    more.add([line])
                    return more
                }
            },
            Row(name: "MeetingExcerpt.label, n rows", sizes: lines) { size in
                let excerpt = Self.excerpt(size, every: 5)
                return {
                    var more = excerpt
                    return more.label(by: LiveVoices())
                }
            },
            Row(name: "MeetingExcerpt.shown, n rows", sizes: lines) { size in
                let excerpt = Self.excerpt(size, every: 5)
                return { excerpt.shown }
            },
            Row(name: "LineMerger, a call of n lines", sizes: lines) { size in
                let heard = (0..<size).map { index in
                    HeardLine(
                        track: index % 2 == 0 ? .you : .call, start: Double(index) * 3,
                        end: Double(index) * 3 + 4, words: [],
                        text: Self.prose(12, seed: UInt64(index + 1)), level: 0.3)
                }
                return {
                    var merger = LineMerger()
                    var settled = 0
                    for line in heard {
                        settled += merger.add(line, onSpeakers: true).count
                        settled += merger.callHeard(through: line.end).count
                    }
                    return settled
                }
            },
        ]
        rows.forEach(Self.run)
    }

    @Test @MainActor func aroundACall() {
        func talk(_ lines: Int, people: Int) -> () -> Any {
            let voices = (0..<8).map { _ in UUID() }
            let invited = InviteList(
                people: (0..<people).map {
                    InviteList.Person(name: Self.coined($0) + " " + Self.coined($0 * 7 + 30))
                })
            let said = (0..<lines).map { index in
                let name = Self.coined(index % people)
                let text =
                    index % 6 == 0
                    ? "Thanks \(name). \(Self.prose(12, seed: UInt64(index + 1)))"
                    : index % 9 == 0
                        ? "\(name), what do you think?" : Self.prose(14, seed: UInt64(index + 1))
                return MeetingTalk.Line(
                    id: Int64(index), voice: .speaker(voices[index % 8]), start: Double(index) * 4,
                    end: Double(index) * 4 + 3, text: text)
            }
            return { MeetingTalk(said, invited: invited).suggestions }
        }
        func events(_ count: Int) -> [CalendarEvent] {
            (0..<count).map { index in
                let start = Self.callStart.addingTimeInterval(Double(index % 160) * 1800)
                return CalendarEvent(
                    title: Self.coined(index), start: start, end: start.addingTimeInterval(3600),
                    origin: .own,
                    notes: Self.prose(80) + " https://meet.google.com/abc-defg-hij",
                    attendees: [
                        CalendarEvent.Attendee(name: "Me", email: nil, isYou: true),
                        CalendarEvent.Attendee(name: Self.coined(index), email: nil),
                    ], externalID: "e\(index)", calendarID: "c\(index % 3)")
            }
        }
        let end = Self.callStart.addingTimeInterval(7 * 86_400)
        let screen = { (size: Int) in
            (0..<(size / 8)).map { index in
                index % 7 == 0 ? Self.coined(index) : Self.common[index % Self.common.count] + "ed"
            }.joined(separator: " ")
        }
        let rows = [
            Row(name: "MeetingTalk, n lines, 10 invited", sizes: [250, 500, 1_000, 2_000]) {
                talk($0, people: 10)
            },
            Row(name: "MeetingTalk, 1000 lines, n invited", sizes: [10, 20, 40, 80, 300]) {
                talk(1_000, people: $0)
            },
            Row(name: "NextCall.first, n events in a week", sizes: [25, 50, 100, 200]) { size in
                let events = events(size)
                return { NextCall.first(from: Self.callStart, until: end, among: events) as Any }
            },
            Row(
                name: "ScreenWords, n characters of window",
                sizes: [25_000, 50_000, 100_000, 200_000]
            ) { size in
                let text = screen(size)
                return { ScreenWords(text: text) }
            },
            Row(name: "ScreenWords, n names given", sizes: [25, 50, 100, 200]) { size in
                let names = (0..<size).map(Self.coined)
                return { ScreenWords(known: names) }
            },
            Row(name: "TodaySummary, n takes today", sizes: [50, 100, 200, 400]) { size in
                let now = AppClock.now
                let rows = (0..<size).map { index in
                    let text = Self.prose(40, seed: UInt64(index + 1))
                    return HistoryRow(
                        TakeRecord(
                            startedAt: now, durationMs: 9_000, rawText: text, finalText: text,
                            mode: .dictate, appName: "Editor"))
                }
                return { TodaySummary(rows: rows, now: now) }
            },
        ]
        rows.forEach(Self.run)
    }
}
