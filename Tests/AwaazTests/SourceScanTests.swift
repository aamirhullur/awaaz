import Foundation
import Testing

// ADR 0013 D353
@Suite nonisolated struct SourceScanTests {
    @Test func aStatementSplitAcrossLinesIsOneStatement() {
        let source = """
            description.muteBehavior =
                muting
                ? .muted : .unmuted
            TimelineView(
                .periodic(from: start, by: 1)
            ) { context in
                Text("a")
            }
            let value = items
                .filter { $0 > 1 }
            """
        let code = SourceScan.statements(of: source).map(\.code)
        #expect(code.contains("description.muteBehavior = muting ? .muted : .unmuted"))
        #expect(code.contains("TimelineView(.periodic(from: start, by: 1)) { context in"))
        #expect(code.contains("let value = items.filter { $0 > 1 }"))
    }

    @Test func aStatementKeepsItsLineAndTellsCodeFromStrings() throws {
        let source = """
            let a = 1
            // URLSession.shared
            let url = URL(string: "https://example.com") // a comment
            """
        let statements = SourceScan.statements(of: source)
        #expect(statements.map(\.line) == [1, 3])
        let url = try #require(statements.last)
        #expect(url.text == #"let url = URL(string: "https://example.com")"#)
        #expect(!url.code.contains("example"))
        #expect(!statements.contains { $0.text.contains("URLSession") })
    }

    @Test(arguments: [
        ("usleep(5)", true), ("Darwin.usleep(5)", true), ("Foundation . usleep(5)", true),
        ("clock.usleep(5)", false), ("myusleep(5)", false), ("let x = usleep", true),
    ])
    func aNameMatchesBareOrUnderAModuleButNotAsAMember(code: String, matches: Bool) {
        #expect(code.contains(SourceScan.regex(SourceScan.name("usleep"))) == matches, "\(code)")
    }

    @Test func aWordBoundaryFallsAtADot() {
        #expect("unified.warmUp()".contains(SourceScan.regex(#"\bwarmUp\("#)))
        #expect(!"unified.warmUp()".contains(try! Regex(#"\bwarmUp\("#)))
    }

    @Test func aReviewedListComparesExactText() {
        let reviewed = ["A.swift": SourceScan.Review(["x = 1", "x = 1"], "why")]
        func differences(_ found: [String: [String]]) -> [String] {
            SourceScan.differences(found, reviewed, rule: "rule", list: "List")
        }
        #expect(differences(["A.swift": ["x = 1", "x = 1"]]).isEmpty)
        #expect(differences(["A.swift": ["x = 1", "x = 2"]]).count == 2, "same count, other text")
        #expect(differences(["A.swift": ["x = 1"]]).count == 1, "a stale entry")
        #expect(differences(["A.swift": ["x = 1", "x = 1"], "B.swift": ["x = 1"]]).count == 1)
    }
}
