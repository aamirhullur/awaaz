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
    static var prediction: Regex<AnyRegexOutput> { SourceScan.regex(#"\bprediction\b"#) }
    static var batch: Regex<AnyRegexOutput> { SourceScan.regex(#"\bpredictions\b"#) }
    static var asynchronous: Regex<AnyRegexOutput> { SourceScan.regex(#"\b(await|async)\b"#) }
    static let allowedPredictions: [String: SourceScan.Review] = [
        "AwaazSpeakers/MLModel+Now.swift": .init(
            ["try pooled { try prediction(from: input, options: options) }"],
            "predictionNow itself, the synchronous call every speaker model goes through"
        )
    ]
    static var logHandle: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(Logger|OSSignposter|OSLog)\s*\(\s*subsystem:\s*(?<subsystem>[^,]+),"#)
    }
    static var definition: Regex<AnyRegexOutput> {
        SourceScan.regex(#"static\s+let\s+subsystem\s*=\s*(?<value>[^\n]+)"#)
    }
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

    static func foreignSubsystems(in text: String) -> [String] {
        let raw = SourceScan.statements(of: text).map(\.text).joined(separator: "\n")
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

    // ADR 0016 D27
    static func coreMLPredictions(in text: String) -> [String] {
        SourceScan.statements(of: text).filter {
            $0.code.contains(Self.prediction)
                || ($0.code.contains(Self.batch) && $0.code.contains(Self.asynchronous))
        }.map(\.text)
    }

    @Test func theSynchronousPredictionsAreLeftAlone() {
        let code = """
            let now = try model.predictionNow(from: provider, options: options)
            let batch = try fbankModel.predictions(from: batch, options: options)
            let said = "a prediction"  // the prediction
            """
        #expect(Self.coreMLPredictions(in: code).isEmpty)
    }

    @Test func everyCoreMLPredictionButTheSynchronousOneIsFound() {
        let code = """
            let output = try await model.prediction(from: provider, options: options)
            _ = try await self.pldaRhoModel
                .prediction(from: provider, options: options)
            let maybe = try await model?.prediction(from: provider)
            let first = try await models[0].prediction(from: provider)
            async let later = model.prediction(from: provider)
            let typed = try await segmentation.prediction(input: input)
            protocol Encoding { func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider }
            let batches = try await model.predictions(from: batch, options: options)
            """
        #expect(Self.coreMLPredictions(in: code).count == 8)
    }

    // ADR 0016 D27
    static func foundPredictions() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() where file.hasPrefix("AwaazSpeakers/") {
            let calls = Self.coreMLPredictions(in: try SourceScan.text(of: file))
            if !calls.isEmpty { found[file] = calls }
        }
        return found
    }

    @Test func theSpeakerModelsPredictOnlyThroughPredictionNow() throws {
        let messages = SourceScan.differences(
            try Self.foundPredictions(), Self.allowedPredictions,
            rule: "call predictionNow, never Core ML's async prediction (ADR 0016 D27)",
            list: "CodeRulesTests.allowedPredictions")
        #expect(messages.isEmpty, "\(messages.joined(separator: "\n"))")
    }

    // ADR 0012 D29
    static func foundSubsystems() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let subsystems = Self.foreignSubsystems(in: try SourceScan.text(of: file))
            if !subsystems.isEmpty { found[file] = subsystems }
        }
        return found
    }

    @Test func everyLoggerAndSignposterUsesTheSharedSubsystem() throws {
        for difference in SourceScan.differences(
            try Self.foundSubsystems(), Self.reviewedSubsystems,
            rule:
                "it logs under a subsystem other than the shared one, the bundle id (ADR 0012 D29)",
            list: "CodeRulesTests.reviewedSubsystems")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }
}
