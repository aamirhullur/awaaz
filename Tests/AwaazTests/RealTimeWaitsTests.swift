import Foundation
import Testing

// ADR 0013 D318
@Suite nonisolated struct RealTimeWaitsTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "AwaazTestSupport/TestClock.swift": (
            2, "run waits on real time only while the awaited work is real, up to its timeout"
        ),
        "AwaazTestSupport/Eventually.swift": (
            2, "polls real work and gives up after 30 s, which only a failing test reaches"
        ),
        "AwaazTests/AppleSpeechRecognizerTests.swift": (
            2, "the installed speech model's finish, raced against a 30 s hang deadline"
        ),
        "AwaazTests/MeetingSoakTests.swift": (
            9,
            "plays a recorded call at its own pace and times the real engine, only when pointed at both"
        ),
        "AwaazTests/FakeVoices.swift": (
            1,
            "a held speaker startup gives up at the real-work limit, which only a failing test reaches"
        ),
        "AwaazTests/PreviewModelHoldTests.swift": (
            1, "lets the wall clock tick so a restarted ring has a later start; nothing waits on it"
        ),
        "AwaazParakeetTests/FakeServer.swift": (
            1, "drips a reply in pieces on the loader's thread, as a slow network does"
        ),
        "AwaazWritingTests/DictionaryMatcherTests.swift": (
            4, "times the matcher for a person's export and prints it; nothing waits on it"
        ),
        "AwaazTests/MeetingStandupTests.swift": (
            1,
            "times the speaker feed, its finish and a press on a real call and prints them; nothing waits on it"
        ),
        "AwaazSpeakersTests/RealCallTests.swift": (
            1,
            "times the speaker pass over an hour of a real call and prints it; nothing waits on it"
        ),
        "AwaazHotkeyTests/KeyEdgeReaderTests.swift": (
            1, "a timestamp the reader carries, never waited on"
        ),
    ]

    static let unsanitized = ["AwaazUITests/", "AwaazE2ETests/"]

    static var forms: [Regex<AnyRegexOutput>] {
        [
            #"Task\s*(<[^>]*>)?\s*\.\s*sleep\b"#,
            #"Thread\s*\.\s*sleep\b"#,
            #"(^|[^\w.])u?sleep\s*\("#,
            #"\.\s*asyncAfter\s*\("#,
            #"(Continuous|Suspending)Clock\s*(\(\)|\.\s*now\b)"#,
            #"DispatchTime\s*\.\s*now\b"#,
            #"Date\s*(\(\)|\.\s*now\b)\s*\.\s*(addingTimeInterval|timeIntervalSince)\b"#,
            #"\bwhile\s+Date\s*(\(\)|\.\s*now\b)"#,
        ].map { try! Regex($0) }
    }

    static func waits(in text: String) -> Int {
        let code = CommentLexer.swift(text).code.joined(separator: "\n")
        let declared = code.matches(of: #/func\s+u?sleep\s*\(/#).count
        return forms.reduce(0) { $0 + code.matches(of: $1).count } - declared
    }

    static func sanitizedTestFiles() -> [String] {
        let root = SourceScan.tests.path(percentEncoded: false)
        guard
            let files = FileManager.default.enumerator(
                at: SourceScan.tests, includingPropertiesForKeys: nil)
        else { return [] }
        return files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            String(String($0.path(percentEncoded: false).dropFirst(root.count)).trimmingPrefix("/"))
        }.filter { file in !unsanitized.contains { file.hasPrefix($0) } }
    }

    @Test(arguments: [
        "try await Task<Never, Never>.sleep(nanoseconds: 1_000_000)",
        "DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { done() }",
        "let deadline = Date().addingTimeInterval(1)",
        "while Date() < deadline { poll() }",
        "try await Task\n    .sleep(for: .milliseconds(30))",
        "Thread.sleep(forTimeInterval: 0.01)",
        "let started = ContinuousClock.now",
    ])
    func everyFormOfARealTimeWaitIsFound(code: String) {
        #expect(Self.waits(in: code) == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "try await clock.sleep(for: .seconds(1))",
        "// try await Task.sleep(for: .seconds(1))",
        #"let fixture = "Thread.sleep(forTimeInterval: 1)""#,
        "#expect(receipt.insertedAt <= Date.now)",
        "public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {}",
    ])
    func aTestClockSleepACommentOrAStringIsNoWait(code: String) {
        #expect(Self.waits(in: code) == 0, "counted: \(code)")
    }

    // ADR 0013 D175
    static let e2eHelper = "AwaazE2ETests/Harness/Wait.swift"

    static let e2eReviewed: [String: (count: Int, why: String)] = [
        "AwaazE2ETests/MeetingLiveTests.swift": (
            4,
            "checks that nothing happens: the panel rests where it opened after 1 s, no line is written while paused across two of the stand-in call's lines, and no panel opens mid-take; nothing in Accessibility marks the end of a wait for nothing"
        ),
        "AwaazE2ETests/Harness/AppSession.swift": (
            1,
            "a screenshot is taken again 150 ms later, 6 times at most, until two frames match, so a window still animating is not compared"
        ),
    ]

    static func found(in files: [String]) throws -> [String: Int] {
        var found: [String: Int] = [:]
        for file in files {
            let count = Self.waits(in: try SourceScan.testText(of: file))
            if count > 0 { found[file] = count }
        }
        return found
    }

    static func check(
        _ found: [String: Int], against reviewed: [String: (count: Int, why: String)], fix: String
    ) {
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                reviewed[file]?.count == count,
                "\(file) waits on real time \(count) times; \(fix), or review it in RealTimeWaitsTests"
            )
        }
        for file in reviewed.keys where found[file] == nil {
            Issue.record("\(file) no longer waits on real time; remove it from RealTimeWaitsTests")
        }
    }

    // ADR 0013 D318
    @Test func everyRealTimeWaitInASanitizedTargetIsReviewed() throws {
        Self.check(
            try Self.found(in: Self.sanitizedTestFiles()), against: Self.reviewed,
            fix:
                "move each wait to a TestClock or to the event it waits for (docs/testing.md, ADR 0013 D318)"
        )
    }

    @Test func everyRealTimeWaitInEndToEndTestsIsInTheWaitHelperOrReviewed() throws {
        let files = SourceScan.testFiles(under: "AwaazE2ETests").filter { $0 != Self.e2eHelper }
        Self.check(
            try Self.found(in: files), against: Self.e2eReviewed,
            fix: "wait on a condition through Wait.until or Wait.value (ADR 0013 D175)")
    }
}
