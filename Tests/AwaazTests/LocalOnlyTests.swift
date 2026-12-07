import Foundation
import Testing

// ADR 0012 D68
@Suite nonisolated struct LocalOnlyTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "AwaazParakeet/Download/ModelDownloader.swift": (
            2, "the model download's session settings, which tests swap for a fake server"
        ),
        "AwaazParakeet/Download/PinnedModel.swift": (
            1, "the one address the app fetches: the pinned English model, checked by its SHA-256"
        ),
        "AwaazParakeet/Download/Transfer.swift": (
            7, "the model download's session and its delegate"
        ),
    ]

    static var network: Regex<AnyRegexOutput> {
        try! Regex(
            #"\bURLSession|\bNWConnection\b|\bNWListener\b|\bCFSocket|\bCFStream|"https?://|\bURLRequest\s*\(\s*url:\s*URL\s*\(\s*string:"#
        )
    }

    @Test func everyFormOfTheNetworkIsFound() {
        let code = [
            "let session = URLSession(configuration: .default)",
            "let connection = NWConnection(host: host, port: 443, using: .tls)",
            "let listener = try NWListener(using: .tcp)",
            #"let url = URL(string: "https://example.com/a")!"#,
            "// URLSession.shared.data(from: url)",
            "let socket = UnixSocket(path: path)",
        ]
        #expect(code.filter { $0.contains(Self.network) && !$0.hasPrefix("//") }.count == 4)
    }

    @Test func nothingButTheModelDownloadReachesTheNetwork() throws {
        let found = try SourceScan.count(Self.network)
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) has \(count) lines that reach the network; Awaaz is local-only and only the model download leaves the Mac (ADR 0012 D68), so review it in LocalOnlyTests"
            )
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record("\(file) no longer reaches the network; remove it from LocalOnlyTests")
        }
    }
}
