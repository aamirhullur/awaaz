import AwaazTestSupport
import Foundation
import Synchronization

// ADR 0013 D208
final class FakeServer: URLProtocol {
    // ADR 0013 D209
    final class Pace: Sendable {
        private let taken = DispatchSemaphore(value: 0)

        func took() { taken.signal() }

        func waitForTake() {
            let giveUp = DispatchTimeInterval.seconds(Int(realWorkGiveUp.components.seconds))
            _ = taken.wait(timeout: DispatchTime.now() + giveUp)
        }
    }

    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        var failure: URLError.Code?
        var pace: Pace?

        static func failing(_ code: URLError.Code) -> Reply {
            Reply(failure: code)
        }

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

    typealias Responder = @Sendable (URLRequest, Int) -> Reply

    private struct Route {
        let responder: Responder
        var requests: [URLRequest] = []
    }

    private static let routes = Mutex<[String: Route]>([:])

    static func serve(_ responder: @escaping Responder) -> URL {
        let host = "test-\(UUID().uuidString.lowercased()).example"
        routes.withLock { $0[host] = Route(responder: responder) }
        return URL(string: "https://\(host)/model.aar")!
    }

    static func requests(to url: URL) -> [URLRequest] {
        routes.withLock { $0[url.host() ?? ""]?.requests ?? [] }
    }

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
        // ADR 0013 D209
        var offset = 0
        for index in 1...8 {
            let end = reply.body.count * index / 8
            guard end > offset else { continue }
            client?.urlProtocol(self, didLoad: reply.body.subdata(in: offset..<end))
            offset = end
            reply.pace?.waitForTake()
        }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
