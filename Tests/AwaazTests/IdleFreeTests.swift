import Foundation
import Testing

// ADR 0012 D62
@Suite nonisolated struct IdleFreeTests {
    typealias Reviewed = [String: (count: Int, why: String)]

    static let repeatingTimers: Reviewed = [
        "AwaazInsert/FieldWatcher.swift": (
            1, "the watcher thread's poll, which runs only while a paste is read back or watched"
        )
    ]

    static let sleepsInLoops: Reviewed = [
        "Awaaz/FixAWord/FixLearning.swift": (1, "#24: fix notices wait for a free pill on a tick"),
        "Awaaz/History/AudioPlayback.swift": (1, "#26: the playhead reads elapsed time on a tick"),
        "Awaaz/Preview/PreviewModel.swift": (
            1, "#34: a notice's hold counts down only while the pointer is off the card"
        ),
        "Awaaz/Take/FocusReturn.swift": (1, "#36: focus return waits for the app to come in front"),
        "Awaaz/Take/TakeCoordinator.swift": (
            2, "#37: the live finish waits for the recognizer; #39: landing re-reads the focus"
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

    static func pattern(_ text: String) -> Regex<AnyRegexOutput> {
        try! Regex<AnyRegexOutput>(text)
    }

    static var timer: Regex<AnyRegexOutput> {
        pattern(
            #"\bTimer(\.init)?\(|scheduledTimer|CFRunLoopTimerCreate|makeTimerSource|Timer\.publish"#
        )
    }
    static var sleep: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])u?sleep\(|\.sleep\("#) }
    static var loop: Regex<AnyRegexOutput> {
        pattern(#"(^|[^\w.])(while|repeat|for\b(?!\s*:))\b"#)
    }
    static var repeatLoop: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])repeat\b"#) }
    static var whereClause: Regex<AnyRegexOutput> { pattern(#"(^|[^\w.])where\b"#) }

    static func condition(_ keyword: Regex<AnyRegexOutput>.Match, of header: String) -> Substring {
        let rest = header[keyword.range.upperBound...]
        guard header[keyword.range].hasSuffix("for") else { return rest }
        return rest.firstMatch(of: whereClause).map { rest[$0.range.upperBound...] } ?? ""
    }

    // ADR 0012 D63
    static func sleepsInLoops(_ text: String) -> Int {
        var loops: [(isLoop: Bool, isRepeat: Bool, parens: Int)] = []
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
                    let keyword = text.matches(of: loop).last
                    if parens == 0, let keyword, !loops.contains(where: \.isLoop) {
                        found += Self.condition(keyword, of: text).matches(of: sleep).count
                    }
                    loops.append((keyword != nil, text.contains(repeatLoop), parens))
                    if parens == 0 { header = [] }
                case UInt8(ascii: "}"):
                    let open = loops.popLast()
                    if (open?.parens ?? 0) == 0 { header = [] }
                    afterRepeat = open?.isRepeat ?? false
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

    private func check(_ found: [String: Int], against reviewed: Reviewed, what: String) {
        for (file, count) in found {
            #expect(
                reviewed[file]?.count == count,
                "\(file) has \(count) \(what); make it event driven, or review it in IdleFreeTests")
        }
        for file in reviewed.keys where found[file] == nil {
            Issue.record("\(file) has no \(what) now; remove it from IdleFreeTests")
        }
    }

    @Test func everyRepeatingTimerIsReviewed() throws {
        check(
            try SourceScan.count(Self.timer), against: Self.repeatingTimers,
            what: "repeating timers")
    }

    @Test func everySleepInALoopIsReviewed() throws {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            let count = Self.sleepsInLoops(try SourceScan.text(of: file))
            if count > 0 { found[file] = count }
        }
        check(found, against: Self.sleepsInLoops, what: "sleeps inside a loop")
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
}
