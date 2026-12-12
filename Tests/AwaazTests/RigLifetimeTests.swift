import AwaazTestSupport
import Foundation
import Testing

// ADR 0013 D430
@Suite nonisolated struct RigLifetimeTests {
    // ADR 0013 D432
    static var made: Regex<AnyRegexOutput> {
        SourceScan.regex(
            SourceScan.name("TakeCoordinator|MeetingCoordinator") + #"\s*(?:\.\s*init\s*)?\("#)
    }

    static var waited: Regex<AnyRegexOutput> {
        SourceScan.regex(SourceScan.name("Leftovers") + #"\s*\("#)
    }

    static func unwaited(in text: String) -> Int {
        let code = SourceScan.code(text)
        return max(0, code.matches(of: made).count - code.matches(of: waited).count)
    }

    @Test(arguments: [
        "let coordinator = TakeCoordinator(preview: preview)",
        "let coordinator = TakeCoordinator.init(preview: preview)",
        "let coordinator = TakeCoordinator (preview: preview)",
        "let meetings = MeetingCoordinator(takes: rig.coordinator, settings: settings)",
        "let relaunched = MeetingCoordinator.init(takes: coordinator, settings: settings)",
    ])
    func aCoordinatorWithNoLeftoversIsFound(code: String) {
        #expect(Self.unwaited(in: code) == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "var parts = TakeCoordinator.Parts()",
        "#expect(TakeCoordinator.mode(for: context, rawShortcutHeld: true) == .raw)",
        "let coordinator = TakeCoordinator(preview: preview)\nleftovers = Leftovers(coordinator, store)",
        "// let coordinator = TakeCoordinator(preview: preview)",
        #"let text = "TakeCoordinator(""#,
        "let coordinator: TakeCoordinator? = nil",
        "var parts = MeetingCoordinator.Parts()",
        "let meetings = MeetingCoordinator(takes: coordinator, settings: settings)\nrig.wait(for: Leftovers(meetings))",
        "#expect(MeetingCoordinatorTests.heard(samples) == text)",
    ])
    func aCoordinatorWithLeftoversOrNoneIsNotFound(code: String) {
        #expect(Self.unwaited(in: code) == 0, "counted: \(code)")
    }

    @Test(.scan) func everyRigWaitsUntilItsCoordinatorIsGone() throws {
        for file in SourceScan.testFiles() {
            let found = Self.unwaited(in: try SourceScan.testText(of: file))
            if found > 0 {
                Issue.record(
                    "\(file) makes \(found) TakeCoordinator or MeetingCoordinator with no Leftovers; wrap the rig in a do block, make Leftovers(coordinator, store) in it, and after it wait until leftovers.gone, or in a take rig pass Leftovers(meetings) to rig.wait(for:), so no task of the coordinator closes its store as the test process exits (ADR 0013 D430, D432)"
                )
            }
        }
    }
}
