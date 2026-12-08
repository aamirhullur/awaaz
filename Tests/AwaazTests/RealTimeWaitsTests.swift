import Foundation
import Testing

// ADR 0013 D318
@Suite nonisolated struct RealTimeWaitsTests {
    static let reviewed: [String: SourceScan.Review] = [
        "AwaazTestSupport/TestClock.swift": .init(
            ["let real = ContinuousClock()", "try? await Task.sleep(for: .milliseconds(2))"],
            "run waits on real time only while the awaited work is real, up to its timeout"),
        "AwaazTestSupport/Eventually.swift": .init(
            ["let real = ContinuousClock()", "try? await Task.sleep(for: .milliseconds(5))"],
            "polls real work and gives up after 30 s, which only a failing test reaches"),
        "AwaazTests/AppleSpeechRecognizerTests.swift": .init(
            [
                "let deadline = Date.now.addingTimeInterval(seconds)",
                "while Date.now < deadline {", "try? await Task.sleep(for: .milliseconds(20))",
            ], "the installed speech model's finish, raced against a 30 s hang deadline"),
        "AwaazTests/MeetingSoakTests.swift": .init(
            [
                "let started = ContinuousClock.now",
                "let run = Run(audio: Double(samples.count) / CallSoak.rate, seconds: (ContinuousClock.now - started).seconds, cpu: CallSoak.cpuSeconds() - cpu, words: (try? outcome.get().words.count) ?? 0, outcome: kind)",
                "var started = wall ?? ContinuousClock.now",
                "started = ContinuousClock.now - .seconds(self.seconds / speed)",
                "try? await Task.sleep(until: started + .seconds(self.seconds / speed), clock: .continuous)",
                "let started = ContinuousClock.now",
                "noteStored(count, at: seconds + (ContinuousClock.now - started).seconds * speed)",
                "noteStored(at: seconds + (ContinuousClock.now - started).seconds * speed)",
                "return (ContinuousClock.now - started).seconds",
                "let pressed = ContinuousClock.now",
                "waits.append((ContinuousClock.now - pressed).seconds * 1000)",
                "let started = ContinuousClock.now",
                "let drained = (ContinuousClock.now - started).seconds",
            ],
            "plays a recorded call at its own pace and times the real engine, the lines stored during Stop and a quit's drain, only when pointed at both; nothing waits on the times"
        ),
        "AwaazTests/FakeVoices.swift": .init(
            ["if gate.wait(timeout: DispatchTime.now() + giveUp) == .timedOut {"],
            "a held speaker startup gives up at the real-work limit, which only a failing test reaches"
        ),
        "AwaazTests/PreviewModelHoldTests.swift": .init(
            ["try await Task.sleep(for: .milliseconds(5))"],
            "lets the wall clock tick so a restarted ring has a later start; nothing waits on it"),
        "AwaazParakeetTests/FakeServer.swift": .init(
            ["_ = taken.wait(timeout: DispatchTime.now() + giveUp)"],
            "a paced reply waits on the loader's thread for the client to take each piece, up to the real-work limit, which only a failing test reaches"
        ),
        "AwaazWritingTests/DictionaryMatcherTests.swift": .init(
            [
                "let started = ContinuousClock.now",
                "print( words.count) ContinuousClock.now - started) )",
                "let clock = ContinuousClock.now", "let elapsed = ContinuousClock.now - clock",
            ], "times the matcher for a person's export and prints it; nothing waits on it"),
        "AwaazTests/MeetingStandupTests.swift": .init(
            ["static let clock = ContinuousClock()"],
            "times the speaker feed, its finish and a press on a real call and prints them; nothing waits on it"
        ),
        "AwaazSpeakersTests/RealCallTests.swift": .init(
            ["let clock = ContinuousClock()"],
            "times the speaker pass over an hour of a real call and prints it; nothing waits on it"),
        "AwaazHotkeyTests/KeyEdgeReaderTests.swift": .init(
            ["static let seen = ContinuousClock.now"],
            "a timestamp the reader carries, never waited on"),
    ]

    static let unsanitized = ["AwaazUITests/", "AwaazE2ETests/"]

    static var forms: [Regex<AnyRegexOutput>] {
        [
            #"Task\s*(<[^>]*>)?\s*\.\s*sleep\b"#,
            #"Thread\s*\.\s*sleep\b"#,
            SourceScan.name("u?sleep") + #"\s*\("#,
            #"\.\s*asyncAfter\s*\("#,
            #"(Continuous|Suspending)Clock\s*(\(\)|\.\s*now\b)"#,
            #"DispatchTime\s*\.\s*now\b"#,
            #"Date\s*(\(\)|\.\s*now\b)\s*\.\s*(addingTimeInterval|timeIntervalSince)\b"#,
            #"\bwhile\s+Date\s*(\(\)|\.\s*now\b)"#,
        ].map { SourceScan.regex($0) }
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
        #expect(Self.waitStatements(in: code).count == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "try await clock.sleep(for: .seconds(1))",
        "// try await Task.sleep(for: .seconds(1))",
        #"let fixture = "Thread.sleep(forTimeInterval: 1)""#,
        "#expect(receipt.insertedAt <= Date.now)",
        "public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {}",
    ])
    func aTestClockSleepACommentOrAStringIsNoWait(code: String) {
        #expect(Self.waitStatements(in: code).isEmpty, "counted: \(code)")
    }

    // ADR 0013 D175
    static let e2eReviewed: [String: SourceScan.Review] = [
        "AwaazE2ETests/Harness/Wait.swift": .init(
            Array(repeating: "let clock = ContinuousClock()", count: 2)
                + Array(repeating: "try await Task.sleep(for: poll)", count: 2),
            "Wait.until and Wait.value themselves: each polls its condition and gives up at its deadline"
        ),
        "AwaazE2ETests/MeetingLiveTests.swift": .init(
            [
                "try await Task.sleep(for: .seconds(1))",
                "try await Task.sleep(for: .seconds(1))",
                "try await Task.sleep(for: MeetingFixture.every + .seconds(1))",
                "try await Task.sleep(for: MeetingFixture.every * 2)",
                "try await Task.sleep(for: MeetingFixture.every * 2 + .seconds(1))",
                "try await Task.sleep(for: .milliseconds(600))",
                "try await Task.sleep(for: .milliseconds(500))",
                "let shown = ContinuousClock.now", "let held = ContinuousClock.now - shown",
                "try await Task.sleep(for: .seconds(11))", "let pressed = ContinuousClock.now",
                "#expect(ContinuousClock.now - pressed < .seconds(1))",
            ],
            "checks that nothing happens: the panel rests where it opened after 1 s, no line is written while paused across two of the stand-in call's lines, no panel opens mid-take, a click on the saved card leaves the focus where it was, and the card holds under the pointer past its time, new lines leave a scrolled-up panel where it was, and nothing records a second after Not now; nothing in Accessibility marks the end of a wait for nothing. The saved card's timings measure how long it stayed and how fast it lifted, never wait on it"
        ),
        "AwaazE2ETests/Harness/AppSession.swift": .init(
            ["try await Task.sleep(for: .milliseconds(150))"],
            "a screenshot is taken again 150 ms later, 6 times at most, until two frames match, so a window still animating is not compared"
        ),
    ]

    static func waitStatements(in text: String) -> [String] {
        SourceScan.statements(of: text).flatMap { statement in
            let declared = statement.code.matches(of: #/func\s+u?sleep\s*\(/#).count
            let count = forms.reduce(0) { $0 + statement.code.matches(of: $1).count } - declared
            return Array(repeating: statement.code, count: count)
        }
    }

    // ADR 0013 D318
    @Test func everyRealTimeWaitInASanitizedTargetIsReviewed() throws {
        var found: [String: [String]] = [:]
        for file in Self.sanitizedTestFiles() {
            let waits = Self.waitStatements(in: try SourceScan.testText(of: file))
            if !waits.isEmpty { found[file] = waits }
        }
        for difference in SourceScan.differences(
            found, Self.reviewed,
            rule:
                "move each wait to a TestClock or to the event it waits for (docs/testing.md, ADR 0013 D318)",
            list: "RealTimeWaitsTests.reviewed")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    @Test func everyRealTimeWaitInEndToEndTestsIsInTheWaitHelperOrReviewed() throws {
        var found: [String: [String]] = [:]
        for file in SourceScan.testFiles(under: "AwaazE2ETests") {
            let waits = Self.waitStatements(in: try SourceScan.testText(of: file))
            if !waits.isEmpty { found[file] = waits }
        }
        for difference in SourceScan.differences(
            found, Self.e2eReviewed,
            rule: "wait on a condition through Wait.until or Wait.value instead (ADR 0013 D175)",
            list: "RealTimeWaitsTests.e2eReviewed")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    @Test func aWaitSplitAcrossLinesOrUnderAModuleIsFound() {
        let code = """
            try await Task
                .sleep(for: .seconds(1))
            Darwin.usleep(5)
            try await clock.sleep(for: .seconds(1))
            """
        #expect(
            Self.waitStatements(in: code) == [
                "try await Task.sleep(for: .seconds(1))", "Darwin.usleep(5)",
            ])
    }
}
