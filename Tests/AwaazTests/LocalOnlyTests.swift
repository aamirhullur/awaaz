import Foundation
import Testing

// ADR 0012 D68
@Suite(.scan) nonisolated struct LocalOnlyTests {
    static let reviewed: [String: SourceScan.Review] = [
        "AwaazParakeet/Download/ModelDownloader.swift": .init(
            [
                "private let configuration: URLSessionConfiguration",
                "public init(archive: ModelArchive, source: URL, folder: URL, configuration: URLSessionConfiguration = .default, resumeDelay: Duration = .milliseconds(500)) {",
            ],
            "the model download's session settings, which tests swap for a fake server"
        ),
        "AwaazParakeet/Download/PinnedModel.swift": .init(
            [
                "public static let english = ModelArchive(name: \"parakeet-unified-en-0.6b\", fileName: \"parakeet-unified-en-0.6b.aar\", sha256: \"823a752d315c9d01cc9b7f17bb200081aedd2e1626e7f835eb3bc87ec346f9e3\", byteCount: 552794375, url: URL(string: \"https://github.com/aamirhullur/awaaz/releases/download/model-parakeet-unified-en-0.6b-823a752d315c/parakeet-unified-en-0.6b.aar\")!)"
            ],
            "the one address the app fetches: the pinned English model, checked by its SHA-256"
        ),
        "AwaazParakeet/Download/Transfer.swift": .init(
            [
                "static func events(for request: URLRequest, in configuration: URLSessionConfiguration) -> AsyncThrowingStream<Event, any Error> {",
                "let session = URLSession(configuration: configuration, delegate: relay, delegateQueue: nil)",
                "private final class Relay: NSObject, URLSessionDataDelegate, Sendable {",
                "func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {",
                "func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {",
                "func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {",
            ],
            "the model download's session and its delegate"
        ),
        "AwaazSpeakers/FluidAudio/OfflineDiarizerManager.swift": .init(
            [
                "logger.warning(\"macOS 14 has a known Apple BNNS bug that can crash offline diarization (EXC_BAD_ACCESS in libBNNS) when predictions run on the BNNS CPU path. Reproduced 1200/1200 with .cpuAndNeuralEngine on hosts without an ANE; serialization does not help. GPU-enabled routing (.all) is reported to stop reproduction but is unverified. Fixed in macOS 15. See https://github.com/FluidInference/FluidAudio/issues/878\")"
            ],
            "a link inside a log message of copied code, never fetched"
        ),
    ]

    static var network: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\bURLSession|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bCFSocket|\bCFStream|\b(https?|wss?)://|\bURLRequest\s*\(\s*url:\s*URL\s*\(\s*string:"#
        )
    }

    static func reaches(in text: String) -> [String] {
        SourceScan.statements(of: text).filter { $0.text.contains(network) }.map(\.text)
    }

    @Test func everyFormOfTheNetworkIsFoundWithItsAddress() {
        let code = """
            let session = URLSession(configuration: .default)
            let connection = NWConnection(host: host, port: 443, using: .tls)
            let listener = try NWListener(using: .tcp)
            let url = URL(string: "https://example.com/a")!
            let other = Foundation.URLSession.shared
            // URLSession.shared.data(from: url)
            let socket = UnixSocket(path: path)
            """
        #expect(
            Self.reaches(in: code) == [
                "let session = URLSession(configuration: .default)",
                "let connection = NWConnection(host: host, port: 443, using: .tls)",
                "let listener = try NWListener(using: .tcp)",
                #"let url = URL(string: "https://example.com/a")!"#,
                "let other = Foundation.URLSession.shared",
            ])
    }

    @Test func aChangedAddressIsNotTheReviewedOne() {
        let reviewed = [
            "A.swift": SourceScan.Review([#"let url = URL(string: "https://example.com/a")!"#], "x")
        ]
        let found = [
            "A.swift": Self.reaches(in: #"let url = URL(string: "https://example.net/a")!"#)
        ]
        #expect(SourceScan.differences(found, reviewed, rule: "r", list: "l").count == 2)
    }

    static func found() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let reaches = Self.reaches(in: try SourceScan.text(of: file))
            if !reaches.isEmpty { found[file] = reaches }
        }
        return found
    }

    @Test func nothingButTheModelDownloadReachesTheNetwork() throws {
        for difference in SourceScan.differences(
            try Self.found(), Self.reviewed,
            rule:
                "it reaches the network; Awaaz is local-only and only the model download leaves the Mac (ADR 0012 D68)",
            list: "LocalOnlyTests")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }
}
