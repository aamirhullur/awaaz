import Foundation
import Testing

// ADR 0012 D62
@Suite(.scan) nonisolated struct IdleFreeTests {
    typealias Reviewed = [String: (count: Int, why: String)]

    static let repeatingTimers: Reviewed = [
        "Awaaz/E2E/BenchControl.swift": (2, "one shot each, bench branch only"),
        "Awaaz/MenuBar/AwaazStatusItem.swift": (1, "one shot, bench branch only"),
        "AwaazInsert/FieldWatcher.swift": (
            1, "the watcher thread's poll, which runs only while a paste is read back or watched"
        ),
        "AwaazAudio/InputUse.swift": (
            1,
            "reads who uses a microphone once a second, only while an input device runs (ADR 0003 D221)"
        ),
    ]

    static let selfRescheduling: Reviewed = [
        "Awaaz/App/Presence.swift": (
            1, "activates once more after the hop to the Dock; the flag set first stops it there"
        )
    ]

    static let sleepsInLoops: Reviewed = [
        "Awaaz/E2E/BenchControl.swift": (1, "plays a file in real time, bench branch only"),
        "Awaaz/Take/TakeCoordinator.swift": (
            1, "the live finish starts one deadline per budget, each sleeping once"
        ),
        "AwaazInsert/Carrier.swift": (
            1,
            "a carried take looks again after a click, backing off; a follow-up onto #39's waiter"
        ),
        "AwaazAudio/MicrophoneCapture.swift": (
            1, "the capture's stop waits out the device's last buffers; a follow-up"
        ),
        "Awaaz/Reliability/CrashNotice.swift": (
            1, "after a crash, looks for the system's report every 2 s, 30 s at most; a follow-up"
        ),
        "Awaaz/Preview/PreviewDemoTake.swift": (
            1, "the onboarding demo take's scripted timeline, on the injected clock"
        ),
        "Awaaz/Meetings/MeetingCoordinator.swift": (
            2,
            "the minutes shown and the call window read while a meeting records, one wake a minute"
                + " (ADR 0017 D20, D25); the quiet end of a meeting with no app on the microphone,"
                + " a deadline that moves to the last speech and wakes only when 15 minutes since"
                + " it could have passed, so about two wakes per 15 minutes at worst, cheaper"
                + " than a timer restarted on every phrase (ADR 0017 D53)"
        ),
        "Awaaz/E2E/MeetingFixture.swift": (
            1, "the E2E stand-in call says a line every 3 s while it records, in E2E builds only"
        ),
        "Awaaz/Tools/ListenCheck.swift": (1, "a command line check that pauses between takes"),
        "Awaaz/Tools/Replay.swift": (
            1, "a command line replay, paced at real time only when asked"
        ),
        "AwaazParakeet/Download/ModelDownloader.swift": (
            1, "waits before resuming a dropped download, a few times at most"
        ),
        "AwaazParakeet/LoadRetry.swift": (
            1, "backs off between tries at loading a model, on the injected clock"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            2,
            "the relaunch helper's own process: it waits for the crashed app to be reaped, and "
                + "between tries at open"
        ),
    ]

    static let tickingTimelines: [String: SourceScan.Review] = [
        "Awaaz/Today/TodayPage.swift": .init(
            ["TimelineView(.everyMinute) { timeline in"],
            "Today's counts turn over at midnight and its times read relative to now; one wake a minute while the page shows (ADR 0011 D299)"
        ),
        "Awaaz/Onboarding/OnboardingMenuBarStrip.swift": .init(
            ["TimelineView(.everyMinute) { context in"],
            "the clock in the drawn menu bar, one wake a minute while onboarding shows it"
        ),
        "Awaaz/Pages/Settings/SettingsCalendarCard.swift": .init(
            ["return TimelineView(.everyMinute) { timeline in"],
            "the next meeting's wait counts down and a passed meeting gives way to the next, one wake a minute while the Meetings tab shows (ADR 0017 D63)"
        ),
        "Awaaz/Preview/PreviewIndicatorView.swift": .init(
            ["TimelineView(.periodic(from: start, by: reduceMotion ? 1 : 1.0 / 30)) { context in"],
            "the carry countdown ring, drawn only while a carried take counts down (ADR 0011 D233)"
        ),
    ]

    static func pattern(_ text: String) -> Regex<AnyRegexOutput> {
        try! Regex<AnyRegexOutput>(text)
    }

    static var timer: Regex<AnyRegexOutput> {
        pattern(
            #"\bTimer(\.init)?\(|scheduledTimer|CFRunLoopTimerCreate|makeTimerSource|Timer\.publish"#
        )
    }
    static var ticking: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\bTimelineView\s*\(\s*(\.\s*)?(everyMinute|periodic\b|animation\b(?!\s*\([^)]*paused:(?!\s*reduceMotion\s*\)))|PeriodicTimelineSchedule|EveryMinuteTimelineSchedule|AnimationTimelineSchedule\s*\(\s*(minimumInterval:[^,)]*)?\))"#
        )
    }
    static var sleep: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])u?sleep\(|\.sleep\("#) }
    static var loop: Regex<AnyRegexOutput> {
        pattern(#"(^|[^\w.])(while|repeat|for\b(?!\s*:))\b"#)
    }
    static var repeatLoop: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])repeat\b"#) }
    static var deferred: Regex<AnyRegexOutput> {
        pattern(#"\.asyncAfter\(|\bTask(\.detached)?\s*(\([^)]*\))?\s*\{"#)
    }
    static var whereClause: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])where\b"#) }

    static func condition(_ keyword: Regex<AnyRegexOutput>.Match, of header: String) -> Substring {
        let rest = header[keyword.range.upperBound...]
        guard header[keyword.range].hasSuffix("for") else { return rest }
        return rest.firstMatch(of: whereClause).map { rest[$0.range.upperBound...] } ?? ""
    }

    // ADR 0012 D63
    static func loopKeyword(
        in header: String, _ loop: Regex<AnyRegexOutput>
    ) -> Regex<AnyRegexOutput>.Match? {
        header.matches(of: loop).last { keyword in
            guard header[keyword.range].hasSuffix("for") else { return true }
            let before = header[..<keyword.range.upperBound].dropLast(3)
            return !"(,".contains(before.last { !$0.isWhitespace } ?? " ")
        }
    }

    // ADR 0012 D63
    static func sleepsInLoops(_ text: String) -> Int {
        var loops: [(isLoop: Bool, isRepeat: Bool, parens: Int, header: [UInt8])] = []
        var header: [UInt8] = []
        var parens = 0
        var afterRepeat = false
        var found = 0
        let (sleep, loop, repeatLoop) = (Self.sleep, Self.loop, Self.repeatLoop)
        guard text.contains(sleep) else { return 0 }
        for line in CommentLexer.swift(text).code {
            let starts = Set(
                line.contains("sleep")
                    ? line.matches(of: sleep).map {
                        line.utf8.distance(from: line.startIndex, to: $0.range.upperBound) - 1
                    } : [])
            for (offset, byte) in line.utf8.enumerated() {
                if starts.contains(offset), afterRepeat || loops.contains(where: \.isLoop) {
                    found += 1
                }
                switch byte {
                case UInt8(ascii: "{"):
                    let text = String(decoding: header, as: UTF8.self)
                    let keyword = Self.loopKeyword(in: text, loop)
                    if parens == 0, let keyword, !loops.contains(where: \.isLoop) {
                        found += Self.condition(keyword, of: text).matches(of: sleep).count
                    }
                    loops.append((keyword != nil, text.contains(repeatLoop), parens, header))
                    (header, parens) = ([], 0)
                case UInt8(ascii: "}"):
                    let open = loops.popLast() ?? (false, false, 0, [])
                    parens = open.parens
                    header = parens > 0 ? open.header + Array("{}".utf8) : []
                    afterRepeat = open.isRepeat
                case UInt8(ascii: ";") where parens == 0:
                    header = []
                    afterRepeat = false
                default:
                    if byte == UInt8(ascii: "(") { parens += 1 }
                    if byte == UInt8(ascii: ")") { parens = max(0, parens - 1) }
                    header.append(byte)
                }
            }
            if afterRepeat, parens == 0 {
                header = []
                afterRepeat = false
            }
            header.append(UInt8(ascii: "\n"))
        }
        return found
    }

    static func closing(_ code: [UInt8], from open: Int) -> Int {
        let pairs: [UInt8: UInt8] = [
            UInt8(ascii: "("): UInt8(ascii: ")"), UInt8(ascii: "{"): UInt8(ascii: "}"),
        ]
        guard let close = pairs[code[open]] else { return open }
        var depth = 0
        for position in open..<code.count {
            if code[position] == code[open] { depth += 1 }
            if code[position] == close { depth -= 1 }
            if depth == 0 { return position }
        }
        return code.count - 1
    }

    // ADR 0012 D64
    static func selfReschedulingCalls(_ text: String) -> Int {
        let deferred = Self.deferred
        guard text.contains(deferred) else { return 0 }
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        func offset(_ index: String.Index) -> Int {
            code.utf8.distance(from: code.startIndex, to: index)
        }
        var found = Set<Int>()
        for function in code.matches(of: #/\bfunc\s+(\w+)[^{]*\{/#) {
            let name = String(function.output.1)
            let open = offset(function.range.upperBound) - 1
            let body = open..<closing(bytes, from: open)
            for call in code.matches(of: deferred) {
                let start = offset(call.range.upperBound) - 1
                guard body.contains(start), !found.contains(start) else { continue }
                var end = closing(bytes, from: start)
                var next = end + 1
                while next < bytes.count, bytes[next] == UInt8(ascii: " ") { next += 1 }
                if bytes[start] == UInt8(ascii: "("), next < bytes.count,
                    bytes[next] == UInt8(ascii: "{")
                {
                    end = closing(bytes, from: next)
                }
                let extent = String(decoding: bytes[start...end], as: UTF8.self)
                if bytes[start] == UInt8(ascii: "{"), !extent.contains(sleep) { continue }
                if extent.contains(try! Regex("\\b\(name)\\b").wordBoundaryKind(.simple)) {
                    found.insert(start)
                }
            }
        }
        return found.count
    }

    private func check(_ found: [String: Int], against reviewed: Reviewed, what: String) {
        for (file, count) in found {
            #expect(
                reviewed[file]?.count == count,
                "\(file) has \(count) \(what); Awaaz is idle-free (ADR 0012 D62): make it event driven, or review it in IdleFreeTests"
            )
        }
        for file in reviewed.keys where found[file] == nil {
            Issue.record("\(file) has no \(what) now; remove it from IdleFreeTests")
        }
    }

    static func foundRepeatingTimers() throws -> [String: Int] {
        try SourceScan.count(Self.timer)
    }

    @Test func everyRepeatingTimerIsReviewed() throws {
        check(
            try Self.foundRepeatingTimers(), against: Self.repeatingTimers,
            what: "repeating timers")
    }

    static func tickingStatements(in text: String) -> [String] {
        SourceScan.statements(of: text).map(\.code).filter { $0.contains(ticking) }
    }

    static func foundTickingTimelines() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let timelines = Self.tickingStatements(in: try SourceScan.text(of: file))
            if !timelines.isEmpty { found[file] = timelines }
        }
        return found
    }

    @Test func everyTimelineThatTicksOnItsOwnIsReviewed() throws {
        for difference in SourceScan.differences(
            try Self.foundTickingTimelines(), Self.tickingTimelines,
            rule:
                "a TimelineView with .everyMinute, .periodic or an .animation that nothing but Reduce Motion pauses wakes on a schedule and Awaaz is idle-free (ADR 0012 D62): make it event driven",
            list: "IdleFreeTests.tickingTimelines")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    @Test func aTimelineCountsOnlyWhenItTicksOnItsOwn() {
        let text = """
            TimelineView(.everyMinute) { timeline in Text("a") }
            TimelineView(.periodic(from: start, by: 1)) { context in Text("b") }
            TimelineView(
                .periodic(
                    from: start, by: 1)
            ) { context in Text("c") }
            TimelineView(.animation) { context in Text("d") }
            TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { _ in Text("e") }
            TimelineView(.animation(paused: !isPlaying)) { _ in Text("f") }
            TimelineView(.explicit(dates)) { _ in Text("g") }
            // TimelineView(.everyMinute) { _ in Text("h") }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { _ in Text("i") }
            TimelineView(.animation(paused: reduceMotion || hasRested)) { _ in Text("j") }
            """
        #expect(Self.tickingStatements(in: text).count == 5)
    }

    static func foundSelfRescheduling() throws -> [String: Int] {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            let count = Self.selfReschedulingCalls(try SourceScan.text(of: file))
            if count > 0 { found[file] = count }
        }
        return found
    }

    @Test func everyCallThatSchedulesItsOwnFunctionIsReviewed() throws {
        check(
            try Self.foundSelfRescheduling(), against: Self.selfRescheduling,
            what: "calls that schedule their own function again")
    }

    static func foundSleepsInLoops() throws -> [String: Int] {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            let count = Self.sleepsInLoops(try SourceScan.text(of: file))
            if count > 0 { found[file] = count }
        }
        return found
    }

    @Test func everySleepInALoopIsReviewed() throws {
        check(
            try Self.foundSleepsInLoops(), against: Self.sleepsInLoops,
            what: "sleeps inside a loop")
    }

    @Test func aSleepCountsOnlyInsideALoop() {
        let text = """
            func a() async {
                try? await Task.sleep(for: .seconds(1))
                for item in items.filter({ $0 > 1 }) {
                    guard item > 2 else { continue }
                    try? await clock.sleep(for: wait)
                }
                while true { usleep(5) }
                repeat {
                    Thread.sleep(forTimeInterval: 1)
                } while busy
                let forward = items.map { $0 }
                Task { try? await Task.sleep(for: .seconds(2)) }
                // while waiting, Task.sleep(for: x)
                let text = "for x in y { Task.sleep(for: z) }"
            }
            """
        #expect(Self.sleepsInLoops(text) == 3)
    }

    @Test func aForArgumentLabelIsNoLoop() {
        let text = """
            private func startHold(for bundleID: String) {
                Task { try? await clock.sleep(for: Self.hold) }
            }
            static func settle(
                for archive: ModelArchive
            ) async {
                try? await Task.sleep(for: .seconds(1))
            }
            func wait(_ id: Int, for reason: String) async {
                try? await Task.sleep(for: .seconds(1))
            }
            func reopen() async {
                for descriptor: Int32 in 0...2 {
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            func each() async {
                items.forEach({ for x in xs { try? await Task.sleep(for: w) } })
            }
            func both() async {
                run({ a() }, { for x in xs { try? await Task.sleep(for: w) } })
            }
            """
        #expect(Self.sleepsInLoops(text) == 3)
    }

    @Test func aLoopInsideAClosureArgumentEndsWithTheClosure() {
        let text = """
            func f() async {
                g({ for x in xs { a() } })
                Task { try? await Task.sleep(for: w) }
            }
            func h() async {
                run({
                    for x in xs { a(x) }
                    Task { try? await Task.sleep(for: w) } })
            }
            func i() async {
                items.forEach({ for x in xs { a() }; if y { try? await Task.sleep(for: w) } })
            }
            func j() async {
                g(b: { for x in xs { a() } })
                Task { try? await Task.sleep(for: w) }
            }
            """
        #expect(Self.sleepsInLoops(text) == 0)
    }

    @Test func aTimerCountsInEveryForm() {
        let text = """
            let a = Timer(timeInterval: 1, repeats: true) { _ in tick() }
            let b = Timer.init(timeInterval: 1, repeats: true) { _ in tick() }
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in tick() }
            let c = DispatchSource.makeTimerSource(queue: queue)
            let d = Timer.publish(every: 1, on: .main, in: .common)
            let timerCount = timers.count
            let e = MyTimer(seconds: 1)
            """
        let found = text.components(separatedBy: "\n").filter { $0.contains(Self.timer) }
        #expect(found.count == 5)
    }

    @Test func aSleepInALoopsConditionCounts() {
        let text = """
            func a() async {
                try? await Task.sleep(for: .seconds(1))
                while (try? await Task.sleep(for: .seconds(1))) != nil {
                    tick()
                }
                repeat {
                    tick()
                } while (try? await clock.sleep(for: wait)) != nil
                if (try? await Task.sleep(for: .seconds(1))) != nil { tick() }
                while busy, items.contains(where: { $0 > 1 }) { tick() }
                for item in items {
                    while (try? await Task.sleep(for: .seconds(1))) != nil { tick() }
                }
            }
            """
        #expect(Self.sleepsInLoops(text) == 3)
    }

    @Test func aSleepEvaluatedOnceBesideALoopDoesNotCount() {
        let text = """
            func a() async {
                repeat { tick() } while busy; try? await Task.sleep(for: .seconds(1))
                for item in await loaded(after: Task.sleep(for: wait)) { tick() }
                for item in items where (try? await Task.sleep(for: wait)) != nil { tick() }
                repeat { tick() } while (try? await clock.sleep(for: wait)) != nil; tick()
            }
            """
        #expect(Self.sleepsInLoops(text) == 2)
    }

    @Test func aCallThatSchedulesItsOwnFunctionAgainCounts() {
        let text = """
            func tick() {
                work()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tick() }
            }
            func poll() {
                queue.asyncAfter(deadline: .now() + 1, execute: poll)
            }
            func retry() {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    retry()
                }
            }
            func later() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { fatalError("tick") }
                // DispatchQueue.main.asyncAfter(deadline: .now()) { later() }
            }
            func start() {
                Task { await retry() }
                Task { start() }
            }
            func ticking() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tick() }
            }
            """
        #expect(Self.selfReschedulingCalls(text) == 3)
    }
}
