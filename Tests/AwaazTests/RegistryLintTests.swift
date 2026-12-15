import AwaazTestSupport
import Foundation
import Testing

// ADR 0014 D125
@Suite nonisolated struct RegistryLintTests {
    typealias Scan = @Sendable () throws -> any Sendable

    static let scans: [String: Scan] = [
        "IdleFreeTests.repeatingTimers": { try IdleFreeTests.foundRepeatingTimers() },
        "IdleFreeTests.selfRescheduling": { try IdleFreeTests.foundSelfRescheduling() },
        "IdleFreeTests.sleepsInLoops": { try IdleFreeTests.foundSleepsInLoops() },
        "IdleFreeTests.tickingTimelines": { try IdleFreeTests.foundTickingTimelines() },
        "ConcurrencyEscapesTests.assumeIsolated": {
            try ConcurrencyEscapesTests.foundAssumeIsolated()
        },
        "ConcurrencyEscapesTests.uncheckedSendable": {
            try ConcurrencyEscapesTests.foundUncheckedSendable()
        },
        "ConcurrencyEscapesTests.detachedInApp": {
            try ConcurrencyEscapesTests.foundDetachedInApp()
        },
        "ConcurrencyEscapesTests.hitTests": { try ConcurrencyEscapesTests.foundHitTests() },
        "LogPrivacyTests.reviewed": { try LogPrivacyTests.found() },
        "RealTimeWaitsTests.reviewed": { try RealTimeWaitsTests.foundSanitized() },
        "RealTimeWaitsTests.e2eReviewed": { try RealTimeWaitsTests.foundEndToEnd() },
        "StaysInBackgroundTests.reviewed": { try StaysInBackgroundTests.found() },
        "ModalLoopTests.reviewed": { try ModalLoopTests.found() },
        "BlockingCallsTests.reviewed": { try BlockingCallsTests.found() },
        "BlockingCallsTests.accessibilityRequests": {
            try BlockingCallsTests.foundAccessibilityRequests()
        },
        "BlockingCallsTests.reviewedHelperCalls": { try BlockingCallsTests.foundHelperCalls() },
        "BlockingCallsTests.processWaits": { try BlockingCallsTests.foundProcessWaits() },
        "CallAudioTests.writers": { try CallAudioTests.foundWriters() },
        "CallAudioTests.recorderUsers": { try CallAudioTests.foundRecorderUsers() },
        "CallAudioTests.mutingTaps": { try CallAudioTests.foundMutingTaps() },
        "LocalOnlyTests.reviewed": { try LocalOnlyTests.found() },
        "CodeRulesTests.reviewedSubsystems": { try CodeRulesTests.foundSubsystems() },
        "CodeRulesTests.allowedPredictions": { try CodeRulesTests.foundPredictions() },
        "MainActorTimeLimitsTests.reviewed": { try MainActorTimeLimitsTests.found() },
        "ProcessEndTests.reviewed": { try ProcessEndTests.found() },
    ]

    // ADR 0014 D126
    static func found() async throws -> [String: String] {
        try await withThrowingTaskGroup(of: (String, String).self) { group in
            for (name, scan) in scans {
                // ADR 0013 D421
                group.addTask {
                    try await ScanTurns.shared.run { (name, try json(try scan())) }
                }
            }
            var found: [String: String] = [:]
            for try await (name, value) in group { found[name] = value }
            return found
        }
    }

    static func json(_ value: Any) throws -> String {
        String(
            decoding: try JSONSerialization.data(
                withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]),
            as: UTF8.self)
    }

    @Test func theLintFindsWhatEachRegistryTestFinds() async throws {
        async let python = ChildProcess.run(
            URL(filePath: "/usr/bin/python3"),
            [
                "-I",
                SourceScan.root.appending(path: "script/registries.py").path(percentEncoded: false),
                "--found",
            ])
        let found = try await Self.found()
        let ported = try await python
        try #require(ported.succeeded, "\(ported.report)")
        let lint = try #require(
            try JSONSerialization.jsonObject(with: ported.output) as? [String: Any])
        #expect(
            Set(lint.keys) == Set(found.keys),
            "script/registries.py scans \(lint.keys.sorted()) and RegistryLintTests \(found.keys.sorted()); every registry is in both"
        )
        for (name, swift) in found.sorted(by: { $0.key < $1.key }) {
            let port = try lint[name].map(Self.json) ?? "nothing"
            #expect(
                port == swift,
                "\(name): script/registries.py finds \(port) and the Swift test finds \(swift); port the change to script/registries.py, the lint that runs before a push (ADR 0014 D125)"
            )
        }
    }
}
