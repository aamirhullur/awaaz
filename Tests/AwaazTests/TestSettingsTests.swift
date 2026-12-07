import Foundation
import Testing

// ADR 0013 D107
@Suite nonisolated struct TestSettingsTests {
    static var call: Regex<AnyRegexOutput> {
        SourceScan.regex(#"UserDefaults\s*\(\s*suiteName:\s*"#)
    }
    static var temporary: Regex<AnyRegexOutput> {
        SourceScan.regex(#"NSTemporaryDirectory\(\)|temporaryDirectory"#)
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

    static func plainSuites(in text: String) -> [String] {
        let code = SourceScan.code(text)
        return code.matches(of: call).compactMap { match in
            let argument = argument(after: match.range.upperBound, in: code)
            guard !argument.contains(temporary) else { return nil }
            let name = argument.trimmingCharacters(in: .whitespaces).trimmingPrefix("self.")
            guard name.wholeMatch(of: /\w+/) != nil else { return String(argument) }
            let assigned = SourceScan.regex(#"\b\#(name)\s*(:[^=\n]*)?=\s*([^\n]+)"#)
            let built = code.matches(of: assigned).contains {
                $0.output[0].substring?.contains(temporary) == true
            }
            return built ? nil : String(argument)
        }
    }

    @Test(arguments: [
        #"let defaults = UserDefaults(suiteName: "awaaz-tests-\(UUID().uuidString)")!"#,
        """
        let suite = "awaaz-remote-door-\\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        """,
        "let defaults = UserDefaults(suiteName: Self.prodBundleID)",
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
        suiteName = FileManager.default.temporaryDirectory.appending(path: "x").path()
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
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
