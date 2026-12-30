import Foundation
import Testing

@testable import Awaaz

// ADR 0010 D109
@Suite struct LaunchFlagTests {
    @Test(
        arguments: [
            ([], nil),
            (["-ApplePersistenceIgnoreState", "YES"], nil),
            (["-AppleLanguages", "(en)", "--open", "takes"], nil),
            (["--listen", "5"], nil),
            (["--listen", "0.5", "--listen-takes", "2", "--listen-save", "/tmp/a.m4a"], nil),
            (["--read-screen", "3", "--heard", "ask about -- the plan"], nil),
            (["--transcribe-list", "list.txt", "--locale", "en_US", "--whole-take-wait"], nil),
            (["--realtime", "--transcribe", "a.wav", "--latency", "70_7_7"], nil),
            (["--prewarm"], nil),
            (["--onboarding-step", "5"], nil),
            (["--history-day", "-3"], nil),
            (["--lissten", "5"], "--lissten is not a flag Awaaz knows"),
            (["--listen=5"], "--listen=5 is not a flag Awaaz knows"),
            (["--prewarm", "--fast"], "--fast is not a flag Awaaz knows"),
            (["--listen", "abc"], "--listen needs a number from 0 to 86400, not abc"),
            (["--listen", "nan"], "--listen needs a number from 0 to 86400, not nan"),
            (["--listen", "-5"], "--listen needs a number from 0 to 86400, not -5"),
            (["--listen"], "--listen needs a number from 0 to 86400"),
            (["--read-screen", "soon"], "--read-screen needs a number from 0 to 86400, not soon"),
            (
                ["--listen", "5", "--listen-takes", "two"],
                "--listen-takes needs a whole number from 1 to 1000, not two"
            ),
            (["--transcribe"], "--transcribe needs a value"),
            (["--transcribe", "--accurate"], "--transcribe needs a value"),
            (["--accurate"], "--accurate only goes with a job, such as --transcribe"),
            (
                ["--onboarding-step", "6"],
                "--onboarding-step needs a whole number from 1 to 5, not 6"
            ),
            (["--open", "today"], "--open needs takes, not today"),
        ] as [([String], String?)])
    func aLaunchIsReadWholeOrRefused(flags: [String], refusal: String?) {
        #expect(LaunchFlag.refusal(of: ["Awaaz"] + flags) == refusal)
    }

    @Test func onlyAJobRunsWithoutTheApp() {
        #expect(LaunchFlag.startsJob(["Awaaz", "--listen", "5"]))
        #expect(LaunchFlag.startsJob(["Awaaz", "--prewarm"]))
        #expect(!LaunchFlag.startsJob(["Awaaz", "--open", "takes"]))
        #expect(!LaunchFlag.startsJob(["Awaaz"]))
    }
}

// ADR 0010 D109
@Suite(.scan) nonisolated struct LaunchFlagTableTests {
    @Test func everyFlagTheAppReadsIsInTheTable() async throws {
        let flag = SourceScan.regex(#""(--[a-z][a-z0-9-]*)""#)
        var read = Set<String>()
        for file in SourceScan.files() where file.hasPrefix("Awaaz/") {
            for match in try SourceScan.text(of: file).matches(of: flag) {
                if let name = match.output[1].substring { read.insert(String(name)) }
            }
        }
        let table = await MainActor.run { Set(LaunchFlag.all.keys) }
        #expect(read.count > 40)
        #expect(read.symmetricDifference(table).sorted() == [])
    }
}
