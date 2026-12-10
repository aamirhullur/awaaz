import AwaazTestSupport
import Foundation
import Testing

// ADR 0014 D125
@Suite nonisolated struct RegistryLintTests {
    static func found() async throws -> [String: Any] {
        try await [
            "IdleFreeTests.repeatingTimers": IdleFreeTests.foundRepeatingTimers(),
            "IdleFreeTests.selfRescheduling": IdleFreeTests.foundSelfRescheduling(),
            "IdleFreeTests.sleepsInLoops": IdleFreeTests.foundSleepsInLoops(),
            "IdleFreeTests.tickingTimelines": IdleFreeTests.foundTickingTimelines(),
            "ConcurrencyEscapesTests.assumeIsolated": ConcurrencyEscapesTests.foundAssumeIsolated(),
            "ConcurrencyEscapesTests.uncheckedSendable":
                ConcurrencyEscapesTests.foundUncheckedSendable(),
            "ConcurrencyEscapesTests.detachedInApp": ConcurrencyEscapesTests.foundDetachedInApp(),
            "ConcurrencyEscapesTests.hitTests": ConcurrencyEscapesTests.foundHitTests(),
            "LogPrivacyTests.reviewed": LogPrivacyTests.found(),
            "RealTimeWaitsTests.reviewed": RealTimeWaitsTests.foundSanitized(),
            "RealTimeWaitsTests.e2eReviewed": RealTimeWaitsTests.foundEndToEnd(),
            "StaysInBackgroundTests.reviewed": StaysInBackgroundTests.found(),
            "ModalLoopTests.reviewed": ModalLoopTests.found(),
            "BlockingCallsTests.reviewed": BlockingCallsTests.found(),
            "BlockingCallsTests.accessibilityRequests":
                BlockingCallsTests.foundAccessibilityRequests(),
            "BlockingCallsTests.reviewedHelperCalls": BlockingCallsTests.foundHelperCalls(),
            "BlockingCallsTests.processWaits": BlockingCallsTests.foundProcessWaits(),
            "CallAudioTests.writers": CallAudioTests.foundWriters(),
            "CallAudioTests.recorderUsers": CallAudioTests.foundRecorderUsers(),
            "CallAudioTests.mutingTaps": CallAudioTests.foundMutingTaps(),
            "LocalOnlyTests.reviewed": LocalOnlyTests.found(),
            "CodeRulesTests.reviewedSubsystems": CodeRulesTests.foundSubsystems(),
            "MainActorTimeLimitsTests.reviewed": MainActorTimeLimitsTests.found(),
        ]
    }

    static func json(_ value: Any) throws -> String {
        String(
            decoding: try JSONSerialization.data(
                withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]),
            as: UTF8.self)
    }

    @Test func theLintFindsWhatEachRegistryTestFinds() async throws {
        let python = try await ChildProcess.run(
            URL(filePath: "/usr/bin/python3"),
            [
                "-I",
                SourceScan.root.appending(path: "script/registries.py").path(percentEncoded: false),
                "--found",
            ])
        try #require(python.succeeded, "\(python.report)")
        let ported = try #require(
            try JSONSerialization.jsonObject(with: python.output) as? [String: Any])
        let found = try await Self.found()
        #expect(
            Set(ported.keys) == Set(found.keys),
            "script/registries.py scans \(ported.keys.sorted()) and RegistryLintTests \(found.keys.sorted()); every registry is in both"
        )
        for (name, value) in found.sorted(by: { $0.key < $1.key }) {
            let swift = try Self.json(value)
            let lint = try ported[name].map(Self.json) ?? "nothing"
            #expect(
                lint == swift,
                "\(name): script/registries.py finds \(lint) and the Swift test finds \(swift); port the change to script/registries.py, the lint that runs before a push (ADR 0014 D125)"
            )
        }
    }
}
