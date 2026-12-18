import Foundation

// ADR 0001 D13
struct Turn {
    let previous: Task<Void, Never>?
    let done: AsyncStream<Void>.Continuation

    static func join(_ line: inout Task<Void, Never>?) -> Turn {
        let (signal, done) = AsyncStream<Void>.makeStream()
        let previous = line
        line = Task {
            for await _ in signal {}
        }
        return Turn(previous: previous, done: done)
    }
}
