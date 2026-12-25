import Foundation
import Testing

// ADR 0013 D356
@Suite(.scan) nonisolated struct CodeRulesTests {
    static func isCopied(_ file: String) -> Bool { file.contains("/FluidAudio/") }
    static func isLibrary(_ file: String) -> Bool { !file.hasPrefix("Awaaz/") }

    static var print: Regex<AnyRegexOutput> {
        SourceScan.regex(SourceScan.name("print|debugPrint|dump") + #"\s*\("#)
    }
    static var vagueType: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(class|struct|enum|actor|protocol|typealias)\s+\w*(Manager|Helper)\b"#)
    }
    static var getter: Regex<AnyRegexOutput> { SourceScan.regex(#"\bfunc\s+get[A-Z]\w*"#) }
    static let allowedPredictions: [String: SourceScan.Review] = [
        "AwaazSpeakers/MLModel+Now.swift": .init(
            ["try prediction(from: input, options: options)"],
            "predictionNow itself, the synchronous call every speaker model goes through"
        )
    ]
    static let sharedSubsystem = #"Bundle.main.bundleIdentifier ?? "com.razah.awaaz""#
    static let subsystems: Set<String> = ["subsystem", "Log.subsystem", "Logger.subsystem"]
    static let reviewedSubsystems: [String: SourceScan.Review] = [
        "AwaazRelaunch/RelaunchWatch.swift": .init(
            ["id"],
            "the relaunch helper logs under the bundle id of the app it watches, Awaaz's or Awaaz Dev's"
        )
    ]

    static func count(_ pattern: Regex<AnyRegexOutput>, in text: String) -> Int {
        SourceScan.code(text).matches(of: pattern).count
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
        #expect(Self.count(Self.print, in: code) == 2)
        #expect(Self.count(Self.vagueType, in: code) == 2)
        #expect(Self.count(Self.getter, in: code) == 1)
    }

    @Test func noLibraryPrints() throws {
        for file in SourceScan.files() where Self.isLibrary(file) {
            let count = Self.count(Self.print, in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) prints \(count) times; library code logs through Logger, never print (ADR 0013 D356)"
            )
        }
    }

    @Test func noManagerHelperOrGetOutsideCopiedCode() throws {
        for file in SourceScan.files() where !Self.isCopied(file) {
            let text = try SourceScan.text(of: file)
            let count = Self.count(Self.vagueType, in: text) + Self.count(Self.getter, in: text)
            #expect(
                count == 0,
                "\(file) names \(count) types Manager or Helper or functions get...; use plain names (ADR 0013 D356)"
            )
        }
    }
}
