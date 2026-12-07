import Foundation
import Testing

// ADR 0013 D343
@Suite nonisolated struct CodeRulesTests {
    static func isCopied(_ file: String) -> Bool { file.contains("/FluidAudio/") }
    static func isLibrary(_ file: String) -> Bool { !file.hasPrefix("Awaaz/") }

    static var print: Regex<AnyRegexOutput> {
        SourceScan.regex(#"(^|[^\w.])(print|debugPrint|dump)\s*\("#)
    }
    static var vagueType: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(class|struct|enum|actor|protocol|typealias)\s+\w*(Manager|Helper)\b"#)
    }
    static var getter: Regex<AnyRegexOutput> { SourceScan.regex(#"\bfunc\s+get[A-Z]\w*"#) }
    static var logHandle: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(Logger|OSSignposter|OSLog)\s*\(\s*subsystem:\s*(?<subsystem>[^,]+),"#)
    }
    static var definition: Regex<AnyRegexOutput> {
        SourceScan.regex(#"static\s+let\s+subsystem\s*=\s*(?<value>[^\n]+)"#)
    }
    static let sharedSubsystem = #"Bundle.main.bundleIdentifier ?? "com.razah.awaaz""#
    static let subsystems: Set<String> = ["subsystem", "Log.subsystem", "Logger.subsystem"]
    static let reviewedSubsystems: [String: String] = [
        "AwaazRelaunch/RelaunchWatch.swift":
            "the relaunch helper logs under the bundle id of the app it watches, Awaaz's or Awaaz Dev's"
    ]

    static func count(_ pattern: Regex<AnyRegexOutput>, in text: String) -> Int {
        SourceScan.code(text).matches(of: pattern).count
    }

    static func foreignSubsystems(in text: String) -> [String] {
        let raw = text.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }.joined(separator: "\n")
        let handles = raw.matches(of: logHandle).compactMap {
            $0.output["subsystem"]?.substring.map { $0.trimmingCharacters(in: .whitespaces) }
        }.filter { !subsystems.contains($0) }
        let definitions = raw.matches(of: definition).compactMap {
            $0.output["value"]?.substring.map { $0.trimmingCharacters(in: .whitespaces) }
        }.filter { $0 != sharedSubsystem }
        return handles + definitions
    }

    @Test func aForeignSubsystemIsFound() {
        let code = """
            static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
            static let audio = Logger(subsystem: subsystem, category: "audio")
            private let signposter = OSSignposter(
                subsystem: "com.fluidaudio.diarization",
                category: .pointsOfInterest
            )
            static let other = Logger(subsystem: "com.example.other", category: "x")
            nonisolated static let app = Logger(subsystem: Logger.subsystem, category: "app")
            """
        #expect(Self.foreignSubsystems(in: code).count == 2)
    }

    @Test func aPrintAVagueNameOrAGetterIsFound() {
        let code = """
            print("heard \\(text)")
            Swift.print(value)
            let printed = formatter.print(x)
            final class DownloadManager {}
            struct PathHelper {}
            func getPartialTranscript() -> String { "" }
            func gather() {}
            """
        #expect(Self.count(Self.print, in: code) == 1)
        #expect(Self.count(Self.vagueType, in: code) == 2)
        #expect(Self.count(Self.getter, in: code) == 1)
    }

    @Test func noLibraryPrints() throws {
        for file in SourceScan.files() where Self.isLibrary(file) {
            let count = Self.count(Self.print, in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) prints \(count) times; library code logs through Logger, never print (AGENTS.md, ADR 0013 D343)"
            )
        }
    }

    @Test func noManagerHelperOrGetOutsideCopiedCode() throws {
        for file in SourceScan.files() where !Self.isCopied(file) {
            let text = try SourceScan.text(of: file)
            let count = Self.count(Self.vagueType, in: text) + Self.count(Self.getter, in: text)
            #expect(
                count == 0,
                "\(file) names \(count) types Manager or Helper or functions get...; use plain names (AGENTS.md, ADR 0013 D343)"
            )
        }
    }

    // ADR 0012 D29
    @Test func everyLoggerAndSignposterUsesTheSharedSubsystem() throws {
        for file in SourceScan.files() where Self.reviewedSubsystems[file] == nil {
            for subsystem in Self.foreignSubsystems(in: try SourceScan.text(of: file)) {
                Issue.record(
                    "\(file) logs under \(subsystem), not the shared subsystem, the bundle id (ADR 0012 D29)"
                )
            }
        }
        for (file, _) in Self.reviewedSubsystems {
            #expect(
                !Self.foreignSubsystems(in: try SourceScan.text(of: file)).isEmpty,
                "\(file) now logs under the shared subsystem; remove it from CodeRulesTests")
        }
    }
}
