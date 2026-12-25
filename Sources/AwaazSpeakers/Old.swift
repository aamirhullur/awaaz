import Foundation

enum Old {
    nonisolated(unsafe) static var linkage = false
    nonisolated(unsafe) static var reconstruction = false
    nonisolated(unsafe) static var slackScale: Float = 1
    nonisolated(unsafe) static var times: [String: Duration] = [:]

    static func time<T>(_ stage: String, _ work: () throws -> T) rethrows -> T {
        let began = ContinuousClock.now
        defer { times[stage] = ContinuousClock.now - began }
        return try work()
    }
}
