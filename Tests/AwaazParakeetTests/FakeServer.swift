import Foundation
import Synchronization

/// A web server inside the test process: a URLProtocol that answers every request of a session
/// configured with it, from the replies a test registers for a host of its own, so tests run
/// side by side without network.
final class FakeServer: URLProtocol {
    /// One answer: a status and headers, then the body, then a failure or the end.
    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        /// The error the transfer ends with after the body, nil for a clean end.
        var failure: URLError.Code?

        /// No answer at all: the transfer fails at once.
        static func failing(_ code: URLError.Code) -> Reply {
            Reply(failure: code)
        }

        /// `body` as a server that honours Range sends it for `request`.
        static func serving(_ body: Data, to request: URLRequest) -> Reply {
            guard let range = request.value(forHTTPHeaderField: "Range"),
                let start = Int(range.dropFirst("bytes=".count).dropLast())
            else { return Reply(body: body) }
            return Reply(
                status: 206,
                headers: ["Content-Range": "bytes \(start)-\(body.count - 1)/\(body.count)"],
                body: body.subdata(in: start..<body.count))
        }
    }

    /// The reply to the `n`th request, counting from 0.
    typealias Responder = @Sendable (URLRequest, Int) -> Reply

    private struct Route {
        let responder: Responder
        var requests: [URLRequest] = []
    }

    private static let routes = Mutex<[String: Route]>([:])

    /// A URL on a host of its own, answered by `responder`.
    static func serve(_ responder: @escaping Responder) -> URL {
        let host = "test-\(UUID().uuidString.lowercased()).example"
        routes.withLock { $0[host] = Route(responder: responder) }
        return URL(string: "https://\(host)/model.aar")!
    }

    /// The requests made to `url`'s host so far.
    static func requests(to url: URL) -> [URLRequest] {
        routes.withLock { $0[url.host() ?? ""]?.requests ?? [] }
    }

    /// A session configuration whose requests all come here.
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = request
        let host = request.url?.host() ?? ""
        let reply: Reply? = Self.routes.withLock { routes in
            guard var route = routes[host] else { return nil }
            let index = route.requests.count
            route.requests.append(request)
            routes[host] = route
            return route.responder(request, index)
        }
        guard let reply, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if reply.body.isEmpty, let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        let response = HTTPURLResponse(
            url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
            headerFields: reply.headers.merging(
                ["Content-Length": "\(reply.body.count)"], uniquingKeysWith: { first, _ in first }))!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        // In pieces a little apart, as a network delivers them, so progress has steps to show:
        // pieces sent at once reach the session as one. This is the loading thread the
        // protocol was started on, not the main thread or a test's.
        let piece = max(1, reply.body.count / 8)
        var offset = 0
        while offset < reply.body.count {
            let end = min(reply.body.count, offset + piece)
            client?.urlProtocol(self, didLoad: reply.body.subdata(in: offset..<end))
            offset = end
            if offset < reply.body.count { Thread.sleep(forTimeInterval: 0.005) }
        }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
