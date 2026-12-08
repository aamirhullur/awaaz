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
            13,
            "plays a recorded call at its own pace and times the real engine, the lines stored during Stop and a quit's drain, only when pointed at both; nothing waits on the times"
        ),
        "AwaazTests/FakeVoices.swift": (
            1,
            "a held speaker startup gives up at the real-work limit, which only a failing test reaches"
        ),
        "AwaazTests/PreviewModelHoldTests.swift": (
            1, "lets the wall clock tick so a restarted ring has a later start; nothing waits on it"
        ),
        "AwaazParakeetTests/FakeServer.swift": (
            1,
            "a paced reply waits on the loader's thread for the client to take each piece, up to the real-work limit, which only a failing test reaches"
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

    @Test func everyRealTimeWaitInASanitizedTargetIsReviewed() throws {
        var found: [String: Int] = [:]
        for file in Self.sanitizedTestFiles() {
            let text = try String(
                contentsOf: SourceScan.tests.appending(path: file), encoding: .utf8)
            let count = Self.waits(in: text)
            if count > 0 { found[file] = count }
        }
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) waits on real time \(count) times; move each wait to a TestClock or to the event it waits for (docs/testing.md), or review it in RealTimeWaitsTests"
            )
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record("\(file) no longer waits on real time; remove it from RealTimeWaitsTests")
        }
    }
}
