import Foundation

// ADR 0013 D318
nonisolated struct RealTimeWaitsTests {
    static let reviewed: [String: SourceScan.Review] = [
        "AwaazTestSupport/TestClock.swift": .init(
            ["let real = ContinuousClock()", "try? await Task.sleep(for: .milliseconds(2))"],
            "run waits on real time only while the awaited work is real, up to its timeout"),
        "AwaazTestSupport/ChildProcess.swift": .init(
            ["try await Task.sleep(for: limit)", "try? await Task.sleep(for: grace)"],
            "the deadline on a child, as a test run of the testing helper: past it the child is stopped and its report says so; and the grace between a stop's SIGTERM and its SIGKILL, which only a child that ignores SIGTERM reaches, and no test result waits on; nothing waits on either when the child exits first"
        ),
        "AwaazTestSupport/Eventually.swift": .init(
            [
                "let real = ContinuousClock()", "try? await Task.sleep(for: .milliseconds(5))",
                "return wait(timeout: .now() + giveUp) == .success",
            ],
            "polls real work, or waits on a held fake's release, and gives up at the real-work limit, which only a failing test reaches"
        ),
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
        "AwaazTests/PreviewModelHoldTests.swift": .init(
            ["try await Task.sleep(for: .milliseconds(5))"],
            "lets the wall clock tick so a restarted ring has a later start; nothing waits on it"),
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
        "AwaazStoreTests/LiveSpeakersBenchmark.swift": .init(
            ["let clock = ContinuousClock()"],
            "times keeping the live speakers of a long call and reading it back and prints them; nothing waits on it"
        ),
        "AwaazStoreTests/TakeWordsStoreTests.swift": .init(
            ["let clock = ContinuousClock()"],
            "times saving and reading takes with and without their heard words and prints it; nothing waits on it"
        ),
        "AwaazSpeakersTests/RealCallTests.swift": .init(
            ["let clock = ContinuousClock()"],
            "times the speaker pass over an hour of a real call and prints it; nothing waits on it"),
        "AwaazSpeakersTests/LiveVoicesBenchTests.swift": .init(
            ["static let clock = ContinuousClock()"],
            "times the speaker pass and each live voice rule on made-up calls and prints it, only when the bench is asked for; nothing waits on it"
        ),
        "AwaazHotkeyTests/KeyEdgeReaderTests.swift": .init(
            ["static let seen = ContinuousClock.now"],
            "a timestamp the reader carries, never waited on"),
    ]

    static let unsanitized = ["AwaazUITests/", "AwaazE2ETests/"]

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
                "try await Task.sleep(for: .seconds(2))",
                "try await Task.sleep(for: MeetingFixture.every + .seconds(1))",
                "try await Task.sleep(for: MeetingFixture.every + .seconds(1))",
                "try await Task.sleep(for: MeetingFixture.every + .seconds(1))",
                "try await Task.sleep(for: MeetingFixture.every * 2)",
                "try await Task.sleep(for: MeetingFixture.every * 2)",
                "try await Task.sleep(for: MeetingFixture.every * 2 + .seconds(1))",
                "try await Task.sleep(for: .milliseconds(600))",
                "try await Task.sleep(for: .milliseconds(500))",
                "let shown = ContinuousClock.now", "let held = ContinuousClock.now - shown",
                "try await Task.sleep(for: .seconds(11))", "let pressed = ContinuousClock.now",
                "#expect(ContinuousClock.now - pressed < .seconds(1))",
                "try await Task.sleep(for: TakeCoordinator.keysBackLimit + .seconds(1))",
            ],
            "checks that nothing happens: the panel rests where it opened after 1 s, a take cancelled by Escape while its press waited for the keys reads and pastes nothing in the app that comes to the front for the whole wait it would have made and a second more, no line is written while paused across two of the stand-in call's lines (also after a take made while paused, its key held 2 s as a person holds it), no panel opens mid-take, a click on the saved card leaves the focus where it was, and the card holds under the pointer past its time, new lines leave a scrolled-up panel where it was, and nothing records a second after Not now; nothing in Accessibility marks the end of a wait for nothing. A pause also waits out the stand-in call's last line from before it, whose audio can arrive one of its lines late, before the lines test moves the scroller, so no new line can put that move back; no Accessibility event marks the last line landing. The saved card's timings measure how long it stayed and how fast it lifted, never wait on it"
        ),
        "AwaazE2ETests/PanelMenuTests.swift": .init(
            [
                "let clock = ContinuousClock()",
                "try? await Task.sleep(until: start + .seconds(answers.asked), clock: clock)",
                "let end = ContinuousClock.now + Self.held",
                "try? await Task.sleep(until: end, clock: .continuous)",
            ],
            "holds the menu open past the 5 s stall limit on purpose and starts a request at each second of it, judged against the time that passed; the wait is the thing under test, with nothing in Accessibility to wait on"
        ),
        "AwaazE2ETests/Harness/AppSession.swift": .init(
            ["try await Task.sleep(for: .milliseconds(150))"],
            "a screenshot is taken again 150 ms later, 6 times at most, until two frames match, so a window still animating is not compared"
        ),
    ]
}
