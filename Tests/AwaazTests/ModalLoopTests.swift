import Foundation
import Testing

@testable import Awaaz

// ADR 0012 D69
@MainActor
@Suite struct ModalLoopTests {
    @MainActor final class Flag {
        var isUp = false
    }

    static var nestedLoop: Regex<AnyRegexOutput> {
        SourceScan.regex(#"runModal\(|\.popUp\(\s*positioning|performClick\(|popUpContextMenu\("#)
    }

    static let owner = "Awaaz/Reliability/ModalLoop.swift"

    private static func answers(
        startingFrom start: @escaping (@escaping () -> Void) -> Void
    ) async -> Bool {
        await withCheckedContinuation { done in
            Task { @MainActor in
                start {
                    let answered = Flag()
                    DispatchQueue.main.async { answered.isUp = true }
                    let giveUp = Date(timeIntervalSinceNow: 2)
                    while !answered.isUp, Date() < giveUp {
                        RunLoop.current.run(
                            mode: .default, before: Date(timeIntervalSinceNow: 0.05))
                    }
                    done.resume(returning: answered.isUp)
                }
            }
        }
    }

    @Test func aLoopRunInsideAMainActorJobHoldsTheMainQueue() async {
        let answered = await Self.answers { loop in loop() }
        #expect(!answered)
    }

    @Test func aLoopStartedThroughModalLoopLetsTheMainQueueAnswer() async {
        let answered = await Self.answers { loop in ModalLoop.run(loop) }
        #expect(answered)
    }

    @Test func everyNestedLoopGoesThroughModalLoop() throws {
        let found = try SourceScan.count(Self.nestedLoop)
        for (file, count) in found where file != Self.owner {
            Issue.record(
                "\(file) runs \(count) menu or modal loops of its own; start them through ModalLoop so the main queue keeps answering (ADR 0012 D69)"
            )
        }
        #expect(found[Self.owner] == 3)
    }
}
