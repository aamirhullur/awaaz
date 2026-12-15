import AwaazTestSupport
import Foundation
import Testing

// ADR 0013 D430
@Suite nonisolated struct RigLifetimeTests {
    // ADR 0013 D432
    // ADR 0013 D434
    static var made: Regex<AnyRegexOutput> {
        SourceScan.regex(
            SourceScan.name("TakeCoordinator|MeetingCoordinator|AppState")
                + #"\s*(?:\.\s*init\s*)?\("#)
    }

    static var bound: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(?:let|var)\s+(\w+)\s*(?::[^=\n]*)?=\s*$"#)
    }

    static var registered: Regex<AnyRegexOutput> {
        SourceScan.regex(SourceScan.name("Leftovers") + #"\s*\(([^)]*)\)"#)
    }

    static func restOfBlock(_ code: Substring) -> Substring {
        var depth = 0
        for index in code.indices {
            if code[index] == "{" { depth += 1 }
            if code[index] == "}" {
                depth -= 1
                if depth < 0 { return code[..<index] }
            }
        }
        return code
    }

    // ADR 0013 D434
    static func arguments(after open: String.Index, in code: String) -> Substring {
        var depth = 1
        for index in code[open...].indices {
            if code[index] == "(" { depth += 1 }
            if code[index] == ")" {
                depth -= 1
                if depth == 0 { return code[open..<index] }
            }
        }
        return code[open...]
    }

    static func isHeldByItsDoor(
        _ construction: Regex<AnyRegexOutput>.Match, in code: String
    ) -> Bool {
        code[construction.range].contains("AppState")
            && arguments(after: construction.range.upperBound, in: code).contains("remoteFolder:")
    }

    static func isWaited(_ construction: Regex<AnyRegexOutput>.Match, in code: String) -> Bool {
        let before = code[..<construction.range.lowerBound]
        let line = before[
            (before.lastIndex(of: "\n").map(before.index(after:)) ?? before.startIndex)...]
        guard let name = line.firstMatch(of: bound)?.output[1].substring else { return false }
        let isApp = code[construction.range].contains("AppState")
        let named = SourceScan.regex(
            #"(?:^|[^\w.])"# + String(name) + (isApp ? #"\s*\.\s*coordinator\b"# : #"\b"#))
        let rest = restOfBlock(code[construction.range.upperBound...])
        return rest.matches(of: registered).contains {
            $0.output[1].substring?.contains(named) ?? false
        }
    }

    static func unwaited(in text: String) -> Int {
        let code = SourceScan.code(text)
        return code.matches(of: made).filter {
            !isWaited($0, in: code) && !isHeldByItsDoor($0, in: code)
        }.count
    }

    @Test(arguments: [
        "let coordinator = TakeCoordinator(preview: preview)",
        "let coordinator = TakeCoordinator.init(preview: preview)",
        "let coordinator = TakeCoordinator (preview: preview)",
        "let meetings = MeetingCoordinator(takes: rig.coordinator, settings: settings)",
        "let relaunched = MeetingCoordinator.init(takes: coordinator, settings: settings)",
        "use(TakeCoordinator(preview: preview))",
        "let meetings = MeetingCoordinator(takes: c, settings: s)\nleftovers = Leftovers(call.meetings)",
        "let meetings = MeetingCoordinator(takes: c, settings: s)\nrig.wait(for: Leftovers(relaunched))",
        "func a() {\n    let meetings = MeetingCoordinator(takes: c, settings: s)\n}\nfunc b() {\n    rig.wait(for: Leftovers(meetings))\n}",
        "let app = AppState(offscreen: nil, defaults: d, storeDirectory: f)",
        "appState = AppState(offscreen: s, defaults: d, storeDirectory: f)\nleftovers = Leftovers(appState, appState.coordinator)",
        "let app = AppState(offscreen: nil, defaults: d, storeDirectory: f)\nleftovers = Leftovers(app)",
        "let app = AppState(offscreen: nil, defaults: d, storeDirectory: f)\nleftovers = Leftovers(app.meetings)",
        "let app = AppState(offscreen: s, defaults: Defaults(folder: f), storeDirectory: f)\nlet remoteFolder: URL? = f",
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
        "do {\n    let meetings = MeetingCoordinator(takes: c, settings: s) { _ in }\n    rig.wait(for: Leftovers(meetings, reopened))\n}",
        "let app = AppState(offscreen: nil, defaults: d, storeDirectory: f)\nleftovers = Leftovers(app, app.coordinator)",
        "let again = AppState(offscreen: s, defaults: d, storeDirectory: f)\nworld.wait(for: Leftovers(again, again.coordinator))",
        "let state: AppState",
        "let world = try AppStateLifetimeTests.World()",
        "app = AppState(\n    offscreen: s, defaults: d, storeDirectory: f, remoteFolder: f)",
    ])
    func aCoordinatorWithLeftoversOrNoneIsNotFound(code: String) {
        #expect(Self.unwaited(in: code) == 0, "counted: \(code)")
    }

    @Test(.scan) func everyRigWaitsUntilItsCoordinatorIsGone() throws {
        for file in SourceScan.testFiles() {
            let found = Self.unwaited(in: try SourceScan.testText(of: file))
            if found > 0 {
                Issue.record(
                    "\(file) makes \(found) TakeCoordinator, MeetingCoordinator or AppState that no Leftovers in the same block names (an AppState by its .coordinator); bind it with let, wrap the rig in a do block, make Leftovers(coordinator, store) or Leftovers(app, app.coordinator, store) in it, and after it wait until leftovers.gone, or in a rig pass the Leftovers to its wait(for:), so no task of the coordinator closes its store as the test process exits (ADR 0013 D430, D432, D434)"
                )
            }
        }
    }
}
