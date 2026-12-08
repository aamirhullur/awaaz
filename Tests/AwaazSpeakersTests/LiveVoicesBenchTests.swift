import AVFAudio
import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D22
/// Compares rules for labelling a call's lines live on made-up calls the Mac's own voices speak: each rule against the sorting at the end, how soon a line has a label, how often a label changes, and what the rule costs.
@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil
            && ProcessInfo.processInfo.environment["AWAAZ_LIVE_BENCH"] == "1",
        "set AWAAZ_SPEAKER_MODELS and AWAAZ_LIVE_BENCH=1 to compare the live voice rules"))
struct LiveVoicesBenchTests {
    struct Line {
        var start: Double
        var end: Double
        var said: [String: Double]
        /// When the panel shows the line: 0.6 s for its phrase to turn final, 0.3 s to hear it.
        var shown: Double { end + 0.9 }
        var speaker: String {
            said.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? ""
        }
    }

    struct Call {
        let name: String
        let audio: [Float]
        let lines: [Line]
    }

    struct Scene {
        let name: String
        let seconds: Double
        let voices: [String: String]
        var joins: [String: Double] = [:]
        let seed: UInt64
    }

    /// Made-up people, each spoken by one of the Mac's voices; Cy is the voice the first call teaches.
    static let scenes = [
        Scene(name: "print", seconds: 90, voices: ["Cy": "Karen", "Gus": "Fred"], seed: 9),
        Scene(name: "two", seconds: 180, voices: ["Ana": "Samantha", "Bo": "Daniel"], seed: 2),
        Scene(
            name: "four", seconds: 300,
            voices: ["Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi"], seed: 4),
        Scene(
            name: "six", seconds: 360,
            voices: [
                "Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi", "Eli": "Kathy",
                "Fay": "Moira",
            ], seed: 6),
        Scene(
            name: "late", seconds: 300,
            voices: ["Gil": "Samantha", "Hal": "Fred", "Ivy": "Tessa", "Jo": "Ralph"],
            joins: ["Jo": 150], seed: 7),
    ]

    static let sentences = [
        "The release slips to Thursday if the export bug is still open.",
        "I looked at the numbers again this morning.", "Can we move the review to after lunch?",
        "Yeah.", "Right.", "Sure.", "Okay, that works.", "Mm, I see.",
        "The new onboarding flow cut the drop off by about a third.",
        "We should ask the design team before we change the empty state.",
        "I have a draft of the pricing page, but the table still needs work.",
        "Let me share my screen for a second.",
        "Nobody on support has seen that error since Tuesday.",
        "The vendor wants a signed copy by the end of the month.",
        "I think the simplest fix is to cache the list on the client.",
        "That sounds risky to me, honestly.", "Who owns the migration script now?",
        "The staging database ran out of disk again last night.",
        "We could split the work into two smaller pieces.",
        "I will write up the notes and send them around.",
        "Does anyone remember why we turned that flag off?",
        "The customer call went well, they want a pilot in March.",
        "Our test suite takes twenty minutes on a cold cache.", "Let's not decide that today.",
        "The mobile build is green again.", "I can take the first pass at the doc.",
        "We need a second reviewer on the billing change.",
        "Hiring is still slow, we have two offers out.",
        "The quarterly plan has too many goals on it.", "Can you hear me okay?",
        "Sorry, I was on mute.", "The search page loads in under a second now.",
        "I am worried about the timeline for the payments work.",
        "Let me check with the platform team and get back to you.",
        "We tried that last year and it did not stick.",
        "If we ship on Monday, we have the whole week to watch it.",
        "The dashboard shows a spike every night around two.", "Good point.", "Exactly.",
        "Got it, thanks.",
    ]

    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// The words in `voice`, 16 kHz mono, trimmed to the speech and set to about -26 dBFS; nil when this Mac has no such voice.
    static func speak(_ text: String, voice: String, into file: URL) throws -> [Float]? {
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = [
            "-v", voice, "-o", file.path(percentEncoded: false), "--file-format=WAVE",
            "--data-format=LEF32@16000", text,
        ]
        try say.run()
        say.waitUntilExit()
        guard say.terminationStatus == 0 else { return nil }
        let read = try AVAudioFile(
            forReading: file, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard read.processingFormat.sampleRate == 16_000,
            let buffer = AVAudioPCMBuffer(
                pcmFormat: read.processingFormat, frameCapacity: AVAudioFrameCount(read.length))
        else { return nil }
        try read.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        let all = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        guard let first = all.firstIndex(where: { abs($0) > 0.003 }),
            let last = all.lastIndex(where: { abs($0) > 0.003 })
        else { return nil }
        let said = all[first...last]
        let rms = (said.reduce(Float(0)) { $0 + $1 * $1 } / Float(said.count)).squareRoot()
        return said.map { $0 * 0.05 / rms }
    }

    /// A call of the scene's people taking turns, with a short overlap now and then; nil when a voice is missing.
    static func make(_ scene: Scene, in folder: URL) throws -> Call? {
        var random = Seeded(state: scene.seed)
        let rate = 16_000.0
        var audio = [Float](repeating: 0, count: Int((scene.seconds + 40) * rate))
        var said: [(start: Double, end: Double, speaker: String)] = []
        let speakers = scene.voices.keys.sorted()
        let file = folder.appending(path: "said.wav")
        var at = 1.0
        var last: String?
        while at < scene.seconds {
            let present = speakers.filter { scene.joins[$0, default: 0] <= at }
            let others = present.filter { $0 != last }
            guard let speaker = (others.isEmpty ? present : others).randomElement(using: &random)
            else { break }
            let count = [1, 1, 1, 2, 2, 3].randomElement(using: &random) ?? 1
            var words: [String] = []
            for _ in 0..<count {
                words.append(sentences.randomElement(using: &random) ?? "Yeah.")
            }
            guard let voice = scene.voices[speaker],
                let samples = try speak(words.joined(separator: " "), voice: voice, into: file)
            else {
                print("BENCH \(scene.name): skipped, this Mac has no voice for \(speaker)")
                return nil
            }
            let first = Int(at * rate)
            guard first + samples.count < audio.count else { break }
            for (index, sample) in samples.enumerated() { audio[first + index] += sample }
            let end = Double(first + samples.count) / rate
            said.append((Double(first) / rate, end, speaker))
            let overlaps = Double.random(in: 0..<1, using: &random) < 0.06
            let gap = Double.random(in: 0.4...1.6, using: &random)
            at = end + (overlaps ? -0.3 : gap)
            last = speaker
        }
        // A pause under 0.6 s keeps one phrase open, so turns that close make one line.
        var lines: [Line] = []
        for piece in said.sorted(by: { $0.start < $1.start }) {
            if var line = lines.last, piece.start - line.end < 0.6 {
                line.end = max(line.end, piece.end)
                line.said[piece.speaker, default: 0] += piece.end - piece.start
                lines[lines.count - 1] = line
            } else {
                lines.append(
                    Line(
                        start: piece.start, end: piece.end,
                        said: [piece.speaker: piece.end - piece.start]))
            }
        }
        let end = Int(((said.map(\.end).max() ?? 0) + 1) * rate)
        return Call(name: scene.name, audio: Array(audio.prefix(end)), lines: lines)
    }

    /// The pass's own windows over audio as it arrives (ADR 0016 D3), keeping every window it runs.
    struct Feeder {
        static let config = OfflineDiarizerConfig.default
        let models: OfflineDiarizerModels
        var feed: WindowFeed
        var findings = Findings()
        var analyses: [WindowAnalysis] = []
        var warmed = false

        init(models: OfflineDiarizerModels) {
            self.models = models
            feed = WindowFeed(
                window: Self.config.samplesPerWindow, step: Self.config.samplesPerStep)
        }

        mutating func add(_ samples: [Float], at start: Double) async throws {
            let first = WindowFeed.sample(at: start)
            for slice in feed.slices(of: samples, at: first) {
                try await run(final: false, silentUntil: first)
                feed.append(slice)
            }
            try await run(final: false, silentUntil: first)
        }

        mutating func run(final: Bool, silentUntil end: Int = 0) async throws {
            let ready = feed.ready(final: final, silentUntil: end)
            if !ready.run.isEmpty {
                let analysis = try await SpeakerPass.analyze(
                    feed.audio, windows: ready.run, models: models, config: Self.config,
                    warmup: !warmed)
                warmed = true
                findings.keep(analysis)
                analyses.append(analysis)
            }
            feed.advance(past: ready)
        }

        mutating func finish() async throws -> SpeakerSorting {
            try await run(final: true)
            let end = Double(feed.received) / Double(WindowFeed.sampleRate)
            let manager = OfflineDiarizerManager(config: Self.config)
            manager.initialize(models: models)
            return SpeakerSorting(try manager.cluster(findings.prepared), until: end)
        }
    }

    enum Step {
        case line(Int)
        case settled(Double)
    }

    struct Event {
        let at: Double
        let step: Step
        var isLine: Bool { if case .line = step { true } else { false } }
    }

    /// When the pass gets what: each line's audio once the line is heard, and the silence the cutter has settled every half second, never past a line not yet heard.
    static func timeline(_ lines: [Line]) -> [Event] {
        var events = lines.indices.map { Event(at: lines[$0].shown, step: .line($0)) }
        let last = (lines.last?.end ?? 0) + 12
        var at = 0.5
        while at < last {
            events.append(Event(at: at, step: .settled(at - 0.6)))
            at += 0.5
        }
        return events.sorted { ($0.at, $0.isLine ? 0 : 1) < ($1.at, $1.isLine ? 0 : 1) }
    }

    struct Played {
        let call: Call
        let events: [Event]
        let analyses: [WindowAnalysis]
        /// The windows run by the end of each event.
        let taken: [Int]
        /// The seconds each event's windows took.
        let took: [Double]
        let sorting: SpeakerSorting
        let work: Double
        let finish: Double
    }

    static func play(_ call: Call, models: OfflineDiarizerModels) async throws -> Played {
        var feeder = Feeder(models: models)
        let events = timeline(call.lines)
        var taken: [Int] = []
        var took: [Double] = []
        var received = 0.0
        var fed = 0
        let clock = ContinuousClock()
        var work = Duration.zero
        for event in events {
            let began = clock.now
            switch event.step {
            case .line(let index):
                let line = call.lines[index]
                let first = Int(line.start * 16_000)
                let last = min(Int(line.end * 16_000), call.audio.count)
                try await feeder.add(Array(call.audio[first..<last]), at: line.start)
                received = max(received, line.end)
                fed = index + 1
            case .settled(let time):
                let bound = fed < call.lines.count ? min(time, call.lines[fed].start) : time
                if bound > received + 0.01 {
                    try await feeder.add([], at: bound)
                    received = bound
                }
            }
            let spent = clock.now - began
            work += spent
            taken.append(feeder.analyses.count)
            took.append(spent / .seconds(1))
        }
        let began = clock.now
        let sorting = try await feeder.finish()
        return Played(
            call: call, events: events, analyses: feeder.analyses, taken: taken, took: took,
            sorting: sorting, work: work / .seconds(1), finish: (clock.now - began) / .seconds(1))
    }

    enum Settle: String, CaseIterable {
        /// A line takes the voice its windows hear most, again with each window, while it is among the latest 30.
        case follows
        /// A line keeps the first voice it shows.
        case firstSticks = "first sticks"
        /// A line follows its windows in the call's first minute, then keeps the first voice it shows.
        case sticksAfterAMinute = "sticks after 1 min"
    }

    struct Shown {
        let settle: Settle
        var voice: [Int?]
        var number: [Int?]
        var first: [Double?]
        var numbers: [Int: Int] = [:]
        var changes = 0
        var late = 0
        var changed: Set<Int> = []

        init(_ settle: Settle, lines: Int) {
            self.settle = settle
            voice = Array(repeating: nil, count: lines)
            number = Array(repeating: nil, count: lines)
            first = Array(repeating: nil, count: lines)
        }

        mutating func see(_ heard: [Int: Int], shown: [Int], at time: Double) {
            for (line, voice) in heard {
                switch settle {
                case .follows: self.voice[line] = voice
                case .firstSticks: if self.voice[line] == nil { self.voice[line] = voice }
                case .sticksAfterAMinute:
                    if self.voice[line] == nil || time < 60 { self.voice[line] = voice }
                }
            }
            for line in shown {
                guard let voice = self.voice[line] else { continue }
                let label = numbers[voice] ?? numbers.count + 1
                numbers[voice] = label
                if number[line] == nil {
                    first[line] = time
                } else if number[line] != label {
                    changes += 1
                    changed.insert(line)
                    if time > 60 { late += 1 }
                }
                number[line] = label
            }
        }
    }

    static func evaluate(
        _ rule: inout any LiveRule, _ played: Played
    ) throws -> (
        shown: [Shown], cpu: Double
    ) {
        let lines = played.call.lines
        var shown = Settle.allCases.map { Shown($0, lines: lines.count) }
        var cpu = Duration.zero
        let clock = ContinuousClock()
        var taken = 0
        func look(at time: Double) {
            let visible = lines.indices.filter { lines[$0].shown <= time + 1e-9 }
            var heard: [Int: Int] = [:]
            for line in visible.suffix(30) {
                heard[line] = rule.voice(from: lines[line].start, to: lines[line].end)
            }
            for index in shown.indices { shown[index].see(heard, shown: visible, at: time) }
        }
        for (index, event) in played.events.enumerated() {
            look(at: event.at)
            let began = clock.now
            while taken < played.taken[index] {
                try rule.take(played.analyses[taken], after: played.analyses[...taken])
                taken += 1
            }
            let spent = clock.now - began
            cpu += spent
            look(at: event.at + played.took[index] + spent / .seconds(1))
        }
        look(at: .infinity)
        return (shown, cpu / .seconds(1))
    }

    @Test func compareTheRules() async throws {
        let models = try await SpeakerModels.load(from: try #require(Fixture.models))
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "live-voices-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var prints: [(name: String, voice: [Float])] = []
        print(
            "BENCH | call | rule | settle | right vs script | same as end, best map | end keeps label: numbered as today, anchored, anchored keeping unsorted | label wait p50 p90 max, over 3 s, never | changes, lines, after 1 min | rule cpu s"
        )
        for scene in Self.scenes {
            guard let call = try Self.make(scene, in: folder) else { continue }
            let played = try await Self.play(call, models: models)
            let lines = call.lines
            let end = lines.map { played.sorting.speaker(from: $0.start, to: $0.end) }
            print(
                "BENCH | \(call.name) | \(lines.count) lines, \(Set(lines.map(\.speaker)).count) people, \(played.analyses.count) windows | pass work \(Self.format(played.work)) s, finish \(Self.format(played.finish)) s | end sort: \(played.sorting.speakers) voices, \(Self.right(lines, end)) right vs script"
            )
            if scene.name == "print" {
                let cy = lines.filter { $0.speaker == "Cy" }
                    .compactMap { played.sorting.speaker(from: $0.start, to: $0.end) }
                let voice = try #require(
                    Dictionary(grouping: cy, by: { $0 }).max { $0.value.count < $1.value.count }?
                        .key)
                prints.append(("Cy", played.sorting.centroids[voice]))
                continue
            }
            var rules: [any LiveRule] = [
                Join(live: LiveVoices(joinWithin: 0.3)), Join(live: LiveVoices()),
                Join(live: LiveVoices(joinWithin: 0.5)), Recluster(models: models, every: 15),
                Recluster(models: models, every: 0),
            ]
            for index in rules.indices {
                let (shown, cpu) = try Self.evaluate(&rules[index], played)
                for row in shown {
                    print(Self.report(call, rules[index], row, end: end, cpu: cpu))
                }
            }
            if !prints.isEmpty { print(Self.naming(played, prints: prints)) }
        }
    }

    static func report(
        _ call: Call, _ rule: any LiveRule, _ shown: Shown, end: [Int?], cpu: Double
    ) -> String {
        let lines = call.lines
        let waits = lines.indices.compactMap { line in
            shown.first[line].map { max(0, $0 - lines[line].shown) }
        }
        .sorted()
        func at(_ share: Double) -> String {
            waits.isEmpty
                ? "-" : format(waits[min(waits.count - 1, Int(share * Double(waits.count)))])
        }
        let endNumbers = numbering(end)
        let today = end.map { $0.flatMap { endNumbers[$0] } }
        let anchored = anchor(shown.number, end)
        let keeping = zip(anchored, shown.number).map { $0 ?? $1 }
        func kept(_ saved: [Int?]) -> Int { zip(shown.number, saved).filter { $0 == $1 }.count }
        return
            "BENCH | \(call.name) | \(rule.name), \(rule.voices) voices | \(shown.settle.rawValue) | \(right(lines, shown.number)) | \(matched(shown.number, end))/\(lines.count) | \(kept(today)), \(kept(anchored)), \(kept(keeping)) | \(at(0.5)) \(at(0.9)) \(waits.last.map(format) ?? "-"), \(waits.filter { $0 > 3 }.count), \(lines.count - waits.count) | \(shown.changes), \(shown.changed.count), \(shown.late) | \(String(format: "%.3f", cpu))"
    }

    static func format(_ seconds: Double) -> String { String(format: "%.2f", seconds) }

    /// Numbers voices in the order their first lines come, as the saved meeting does (ADR 0016 D15).
    static func numbering(_ voices: [Int?]) -> [Int: Int] {
        var numbers: [Int: Int] = [:]
        for case let voice? in voices where numbers[voice] == nil {
            numbers[voice] = numbers.count + 1
        }
        return numbers
    }

    /// The end's voices numbered as the panel numbered the lines they share most, and the rest after them.
    static func anchor(_ shown: [Int?], _ end: [Int?]) -> [Int?] {
        let labels = Set(shown.compactMap { $0 }).sorted()
        let voices = Set(end.compactMap { $0 }).sorted()
        var shared = voices.map { _ in [Double](repeating: 0, count: labels.count) }
        for case let (label?, voice?) in zip(shown, end) {
            shared[voices.firstIndex(of: voice) ?? 0][labels.firstIndex(of: label) ?? 0] += 1
        }
        let pick = pairUp(shared, columns: labels.count)
        var next = (labels.max() ?? 0) + 1
        var mapped: [Int: Int] = [:]
        for case let voice? in end where mapped[voice] == nil {
            let row = voices.firstIndex(of: voice) ?? 0
            if let column = pick[row] {
                mapped[voice] = labels[column]
            } else {
                mapped[voice] = next
                next += 1
            }
        }
        return end.map { $0.flatMap { mapped[$0] } }
    }

    /// How many lines two labellings give the same person, under the best one to one map.
    static func matched(_ a: [Int?], _ b: [Int?]) -> Int {
        let left = Set(a.compactMap { $0 }).sorted()
        let right = Set(b.compactMap { $0 }).sorted()
        var shared = left.map { _ in [Double](repeating: 0, count: right.count) }
        for case let (x?, y?) in zip(a, b) {
            shared[left.firstIndex(of: x) ?? 0][right.firstIndex(of: y) ?? 0] += 1
        }
        let pick = pairUp(shared, columns: right.count)
        return left.indices.reduce(0) { total, row in
            total + (pick[row].map { Int(shared[row][$0]) } ?? 0)
        }
    }

    static func right(_ lines: [Line], _ labels: [Int?]) -> String {
        let people = Set(lines.map(\.speaker)).sorted()
        let ids = Set(labels.compactMap { $0 }).sorted()
        var shared = ids.map { _ in [Double](repeating: 0, count: people.count) }
        for (line, label) in zip(lines, labels) {
            guard let label else { continue }
            shared[ids.firstIndex(of: label) ?? 0][people.firstIndex(of: line.speaker) ?? 0] += 1
        }
        let pick = pairUp(shared, columns: people.count)
        let right = ids.indices.reduce(0) { total, row in
            total + (pick[row].map { Int(shared[row][$0]) } ?? 0)
        }
        return "\(right)/\(lines.count), \(labels.filter { $0 == nil }.count) unlabeled"
    }

    static func naming(_ played: Played, prints: [(name: String, voice: [Float])]) -> String {
        var live = LiveVoices()
        var named: [Int: (name: String, at: Double)] = [:]
        var taken = 0
        for (index, event) in played.events.enumerated() {
            while taken < played.taken[index] {
                live.take(played.analyses[taken])
                taken += 1
            }
            for (voice, heard) in live.voices.enumerated() where named[voice] == nil {
                if case .named(let which) = VoiceprintMatch.match(
                    heard.embedding, speech: heard.speech, against: prints.map(\.voice))
                {
                    named[voice] = (prints[which].name, event.at)
                }
            }
        }
        let lines = played.call.lines
        var whose: [Int: [String: Double]] = [:]
        for line in lines {
            guard let voice = live.voice(from: line.start, to: line.end) else { continue }
            for (person, seconds) in line.said {
                whose[voice, default: [:]][person, default: 0] += seconds
            }
        }
        func who(_ voice: Int) -> String {
            whose[voice]?.max { $0.value < $1.value }?.key ?? "nobody"
        }
        var cy = 0.0
        var thirty: Double?
        for line in lines {
            cy += line.said["Cy"] ?? 0
            if thirty == nil, cy >= 30 { thirty = line.end }
        }
        let names = named.sorted { $0.key < $1.key }.map { voice, name in
            "voice \(voice) (\(who(voice))) named \(name.name) at \(format(name.at)) s"
        }
        let near = live.voices.enumerated().map { voice, heard in
            let distance = VoiceprintMatch.distance(heard.embedding, prints[0].voice) ?? -1
            return "\(voice) \(who(voice)) \(format(distance))"
        }
        return
            "BENCH | naming | \(played.call.name) | Cy has 30 s of speech by \(thirty.map(format) ?? "never") | \(names.isEmpty ? "nobody named" : names.joined(separator: ", ")) | distance to Cy's voiceprint: \(near.joined(separator: ", "))"
    }
}

/// Picks, for each row, the column that makes the total weight largest, one row per column; nil where the row shares nothing with its column.
func pairUp(_ weights: [[Double]], columns: Int) -> [Int?] {
    let size = max(weights.count, columns)
    guard size > 0 else { return [] }
    let scaled = weights.map { row in row.map { Int(($0 * 100).rounded()) } }
    let most = scaled.flatMap { $0 }.max() ?? 0
    var cost = [Int](repeating: most, count: size * size)
    for (row, values) in scaled.enumerated() {
        for (column, value) in values.enumerated() { cost[row * size + column] = most - value }
    }
    let pick = HungarianAssignment.solve(costSquare: cost, n: size)
    return weights.indices.map { row in
        let column = pick[row]
        return column < columns && weights[row][column] > 0 ? column : nil
    }
}

/// One way to label a call's lines while it records.
protocol LiveRule {
    var name: String { get }
    var voices: Int { get }
    mutating func take(_ analysis: WindowAnalysis, after all: ArraySlice<WindowAnalysis>) throws
    func voice(from start: Double, to end: Double) -> Int?
}

/// Each window's voices join the nearest voice heard so far, or start their own (LiveVoices).
struct Join: LiveRule {
    var live: LiveVoices
    var name: String { "join within \(live.joinWithin)" }
    var voices: Int { live.voices.count }

    mutating func take(_ analysis: WindowAnalysis, after all: ArraySlice<WindowAnalysis>) {
        live.take(analysis)
    }

    func voice(from start: Double, to end: Double) -> Int? {
        live.voice(from: start, to: end)
    }
}

/// The sorting the call gets at its end, run again over the windows so far every `every` windows (0: each time the windows grow by a quarter), with Join between runs; each run takes over the numbers the lines already show.
struct Recluster: LiveRule {
    let models: OfflineDiarizerModels
    let every: Int
    var live = LiveVoices()
    var sorting: SpeakerSorting?
    var until = 0.0
    var fromSorting: [Int: Int] = [:]
    var fromLive: [Int: Int] = [:]
    var made = 0
    var last = 0
    var runs = 0

    init(models: OfflineDiarizerModels, every: Int) {
        self.models = models
        self.every = every
    }

    var name: String {
        every > 0 ? "recluster every \(every) windows" : "recluster as windows grow a quarter"
    }
    var voices: Int { made }

    mutating func take(_ analysis: WindowAnalysis, after all: ArraySlice<WindowAnalysis>) throws {
        live.take(analysis)
        let due = every > 0 ? all.count - last >= every : all.count - last >= max(15, last / 4)
        if due { try recluster(all) }
        for voice in live.voices.indices where fromLive[voice] == nil {
            fromLive[voice] = made
            made += 1
        }
    }

    mutating func recluster(_ all: ArraySlice<WindowAnalysis>) throws {
        var findings = Findings()
        for analysis in all { findings.keep(analysis) }
        let manager = OfflineDiarizerManager(config: .default)
        manager.initialize(models: models)
        let end = (all.last?.offsets.last ?? 0) + 10
        last = all.count
        guard let result = try? manager.cluster(findings.prepared) else { return }
        let fresh = SpeakerSorting(result, until: end)
        runs += 1
        let ids = Array(0..<made)
        var shared = (0..<fresh.speakers).map { _ in [Double](repeating: 0, count: ids.count) }
        for span in fresh.spans {
            guard let shown = voice(from: span.start, to: span.end) else { continue }
            shared[span.speaker][shown] += span.end - span.start
        }
        let pick = pairUp(shared, columns: ids.count)
        var mapped: [Int: Int] = [:]
        for speaker in 0..<fresh.speakers {
            if let column = pick[speaker] {
                mapped[speaker] = ids[column]
            } else {
                mapped[speaker] = made
                made += 1
            }
        }
        var heard = live.voices.indices.map { _ in [Double](repeating: 0, count: fresh.speakers) }
        for span in fresh.spans {
            guard let voice = live.voice(from: span.start, to: span.end) else { continue }
            heard[voice][span.speaker] += span.end - span.start
        }
        let joined = pairUp(heard, columns: fresh.speakers)
        for voice in live.voices.indices {
            if let speaker = joined[voice], let id = mapped[speaker] { fromLive[voice] = id }
        }
        fromSorting = mapped
        sorting = fresh
        until = end
    }

    func voice(from start: Double, to end: Double) -> Int? {
        if let sorting, end <= until, let speaker = sorting.speaker(from: start, to: end) {
            return fromSorting[speaker]
        }
        return live.voice(from: start, to: end).flatMap { fromLive[$0] }
    }
}
