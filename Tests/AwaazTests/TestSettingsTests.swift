import AwaazTestSupport
import Foundation
import Testing

// ADR 0013 D391
@Suite nonisolated struct TestSettingsTests {
    static let owner = "AwaazTestSupport/TestDefaults.swift"

    static var call: Regex<AnyRegexOutput> {
        SourceScan.regex(#"(UserDefaults\s*(\.\s*init)?|(^|[^\w])\.init)\s*\(\s*suiteName:\s*"#)
    }

    static func suites(in text: String) -> Int {
        SourceScan.code(text).matches(of: call).count
    }

    @Test(arguments: [
        #"let defaults = UserDefaults(suiteName: "awaaz-tests-\(UUID().uuidString)")!"#,
        #"let defaults = try #require(UserDefaults(suiteName: NSTemporaryDirectory() + "a"))"#,
        "let defaults = UserDefaults(suiteName: Self.prodBundleID)",
        #"let defaults = UserDefaults.init(suiteName: "plain")"#,
        #"let defaults: UserDefaults? = .init(suiteName: "plain")"#,
        """
        let defaults = UserDefaults(
            suiteName: suite)
        """,
    ])
    func aSuiteOpenedByHandIsFound(code: String) {
        #expect(Self.suites(in: code) == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "let defaults = TestDefaults()",
        #"// let defaults = UserDefaults(suiteName: "plain")"#,
        "defaults.removePersistentDomain(forName: name)",
    ])
    func aSuiteFromTheOwnerIsNotFound(code: String) {
        #expect(Self.suites(in: code) == 0, "counted: \(code)")
    }

    @Test func onlyTestDefaultsOpensASettingsSuite() throws {
        for file in SourceScan.testFiles() where file != Self.owner {
            let found = Self.suites(in: try SourceScan.testText(of: file))
            if found > 0 {
                Issue.record(
                    "\(file) opens UserDefaults(suiteName:) \(found) times; use TestDefaults, which removes the suite and its plist when the test lets go of it (ADR 0013 D391)"
                )
            }
        }
    }

    @Test func aReleasedSuiteLeavesNoFileBehind() async {
        var file = ""
        do {
            let defaults = TestDefaults()
            file = defaults.file
            defaults.set(1, forKey: "written")
            #expect(defaults.integer(forKey: "written") == 1)
            #expect(file.hasPrefix(NSTemporaryDirectory()))
            #expect(
                await eventually { FileManager.default.fileExists(atPath: file) },
                "the suite never wrote its plist, so the check below proves nothing")
        }
        #expect(!FileManager.default.fileExists(atPath: file))
    }

    static let holdKey = "AWAAZ_TEST_DEFAULTS_HOLD"

    @Test func aSuiteHeldUntilExitIsRemovedThen() throws {
        guard ProcessInfo.processInfo.environment[Self.holdKey] == nil else { return }
        let arguments = CommandLine.arguments
        let bundle = try #require(
            arguments.firstIndex(of: "--test-bundle-path").map { arguments[$0 + 1] },
            "run by \(arguments), not the testing helper this re-runs")
        let out = NSTemporaryDirectory() + "awaaz-hold-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: out) }
        let child = Process()
        child.executableURL = URL(filePath: arguments[0])
        child.arguments = [
            "--test-bundle-path", bundle, "--testing-library", "swift-testing",
            "--filter", "holdsASuiteUntilExit",
        ]
        child.environment = ProcessInfo.processInfo.environment.merging([Self.holdKey: out]) {
            $1
        }
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        child.waitUntilExit()
        #expect(child.terminationStatus == 0)
        let file = try String(contentsOfFile: out, encoding: .utf8)
        #expect(file.hasPrefix(NSTemporaryDirectory()))
        #expect(!FileManager.default.fileExists(atPath: file))
    }

    @Test func holdsASuiteUntilExit() async throws {
        guard let out = ProcessInfo.processInfo.environment[Self.holdKey] else { return }
        let defaults = TestDefaults()
        defaults.set(1, forKey: "held")
        defaults.synchronize()
        let file = defaults.file
        try #require(await eventually { FileManager.default.fileExists(atPath: file) })
        try file.write(toFile: out, atomically: true, encoding: .utf8)
        _ = Unmanaged.passRetained(defaults)
    }
}
