import Foundation
import Testing

// ADR 0013 D107
@Suite nonisolated struct TestSettingsTests {
    static var call: Regex<AnyRegexOutput> {
        SourceScan.regex(#"(UserDefaults\s*(\.\s*init)?|(^|[^\w])\.init)\s*\(\s*suiteName:\s*"#)
    }
    static var temporary: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\bNSTemporaryDirectory\s*\(\s*\)|\btemporaryDirectory\b"#)
    }

    static func argument(after start: String.Index, in code: String) -> Substring {
        var depth = 0
        var end = start
        while end < code.endIndex {
            if code[end] == "(" { depth += 1 }
            if code[end] == ")" {
                if depth == 0 { break }
                depth -= 1
            }
            end = code.index(after: end)
        }
        return code[start..<end]
    }

    static func offset(of index: String.Index, in code: String) -> Int {
        code.utf8.distance(from: code.startIndex, to: index)
    }

    static func assignment(of name: Substring, before offset: Int, in code: String) -> Substring? {
        let scopes = SourceScan.openBraces(at: offset, in: code)
        let pattern = SourceScan.regex(#"\b\#(name)\s*(:[^=\n]*)?=(?!=)\s*(?<value>[^\n]+)"#)
        return code.matches(of: pattern).last { match in
            let at = Self.offset(of: match.range.lowerBound, in: code)
            let own = SourceScan.openBraces(at: at, in: code)
            return at < offset && own.count <= scopes.count
                && Array(scopes.prefix(own.count)) == own
        }?.output["value"]?.substring
    }

    static func plainSuites(in text: String) -> [String] {
        let code = SourceScan.code(text)
        return code.matches(of: call).compactMap { match in
            let argument = argument(after: match.range.upperBound, in: code)
            guard !argument.contains(temporary) else { return nil }
            let name = argument.trimmingCharacters(in: .whitespaces).trimmingPrefix("self.")
            guard name.wholeMatch(of: /\w+/) != nil,
                let value = assignment(
                    of: name, before: offset(of: match.range.lowerBound, in: code), in: code),
                value.contains(temporary)
            else { return String(argument) }
            return nil
        }
    }

    @Test(arguments: [
        #"let defaults = UserDefaults(suiteName: "awaaz-tests-\(UUID().uuidString)")!"#,
        """
        let suite = "awaaz-remote-door-\\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        """,
        "let defaults = UserDefaults(suiteName: Self.prodBundleID)",
        #"let defaults = UserDefaults.init(suiteName: "plain")"#,
        #"let defaults: UserDefaults? = .init(suiteName: "plain")"#,
        """
        func a() {
            let suite = NSTemporaryDirectory() + "a"
            _ = suite
        }
        func b() {
            let defaults = UserDefaults(suiteName: suite)
        }
        """,
        """
        func c() {
            var suite = NSTemporaryDirectory() + "a"
            suite = "plain"
            let defaults = UserDefaults(
                suiteName: suite)
        }
        """,
    ])
    func aSuiteWithAPlainNameIsFound(code: String) {
        #expect(Self.plainSuites(in: code).count == 1, "missed: \(code)")
    }

    @Test(arguments: [
        #"let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)")!"#,
        """
        private let suite = NSTemporaryDirectory() + "awaaz-tests-\\(UUID().uuidString)"
        func make() throws -> UserDefaults { try #require(UserDefaults(suiteName: suite)) }
        """,
        """
        init() {
            suiteName = FileManager.default.temporaryDirectory.appending(path: "x").path()
            let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        }
        """,
        #"// let defaults = UserDefaults(suiteName: "plain")"#,
    ])
    func aSuiteInTheTempFolderIsNotFound(code: String) {
        #expect(Self.plainSuites(in: code).isEmpty, "counted: \(code)")
    }

    @Test func everyTestSettingsSuiteLivesInTheTempFolder() throws {
        for file in SourceScan.testFiles() {
            for suite in Self.plainSuites(in: try SourceScan.testText(of: file)) {
                Issue.record(
                    "\(file) opens UserDefaults(suiteName: \(suite)), a plain name that leaves a plist in ~/Library/Preferences on every run; build the name from NSTemporaryDirectory() (ADR 0013 D107)"
                )
            }
        }
    }
}
