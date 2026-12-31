import Foundation

// ADR 0012 D68
nonisolated struct LocalOnlyTests {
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
    ]
}
