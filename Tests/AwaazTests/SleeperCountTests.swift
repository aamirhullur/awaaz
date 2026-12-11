import Testing

// ADR 0013 D407
@Suite(.scan) nonisolated struct SleeperCountTests {
    static var counted: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\.\s*(?:sleeping|(?:deadlines|pending)\s*\.\s*count)\b(?!\s*(?:==|!=|<=|>=|<|>)\s*\d)"#
        )
    }

    static func counts(in text: String) -> [String] {
        SourceScan.statements(of: text).filter { $0.code.contains(counted) }.map(\.code)
    }

    @Test(arguments: [
        "let resting = clock.sleeping",
        "try #require(await eventually { call.rig.clock.sleeping == resting + 1 })",
        "#expect(await eventually { clock.sleeping > idle })",
        "#expect(\n    clock.sleeping\n        == resting)",
        "try #require(await eventually { clock.deadlines.count == resting + 1 })",
        "let before = clock.pending.count",
    ])
    func aCountTakenBeforeIsFound(code: String) {
        #expect(Self.counts(in: code).count == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "#expect(clock.sleeping == 0)",
        "#expect(await eventually { clock.sleeping == 1 || microphone.stops > 0 })",
        "try #require(await eventually { clock.deadlines.contains(minute) })",
        "#expect(clock.deadlines.count == 0)",
        #"let note = "clock.sleeping == resting""#,
        "public var sleeping: Int { state.withLock { $0.sleepers.count } }",
    ])
    func aFixedCountOrANamedSleepIsNoCountTakenBefore(code: String) {
        #expect(Self.counts(in: code).isEmpty, "counted: \(code)")
    }

    @Test func noTestComparesSleepersWithACountTakenBefore() throws {
        for file in SourceScan.testFiles() {
            for statement in Self.counts(in: try SourceScan.testText(of: file)) {
                Issue.record(
                    Comment(
                        rawValue:
                            "\(file): \(statement)\n  counts sleepers against a count taken before; name the sleep by its deadline in `deadlines`, or compare with a fixed number (ADR 0013 D407)"
                    ))
            }
        }
    }
}
