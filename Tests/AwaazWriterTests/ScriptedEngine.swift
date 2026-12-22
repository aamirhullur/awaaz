import Synchronization

@testable import AwaazWriter

final class EngineLog: Sendable {
    struct Seen {
        var loads = 0
        var freed = 0
        var reads: [Int] = []
    }

    private let state = Mutex(Seen())

    var seen: Seen { state.withLock { $0 } }

    func note(_ change: (inout Seen) -> Void) {
        state.withLock { change(&$0) }
    }
}

// ADR 0020 D3
final class ScriptedEngine: WriterEngine {
    let contextSize = 4096

    private let log: EngineLog
    private let reply: String?
    private let onRead: @Sendable () throws -> Void
    private var heard: [Int32] = []
    private var made = 0

    init(
        _ log: EngineLog, reply: String? = nil,
        onRead: @escaping @Sendable () throws -> Void = {}
    ) {
        self.log = log
        self.reply = reply
        self.onRead = onRead
        log.note { $0.loads += 1 }
    }

    deinit { log.note { $0.freed += 1 } }

    func tokens(of prompt: [PromptPiece]) -> [Int32] {
        for case .text(let text) in prompt where text.hasPrefix("user\n") {
            return text.utf8.dropFirst(5).map { Int32($0) }
        }
        return []
    }

    func forget() {
        heard = []
        made = 0
    }

    func read(_ tokens: ArraySlice<Int32>) throws {
        if made == 0 { heard += tokens }
        log.note { $0.reads.append(tokens.count) }
        try onRead()
    }

    func next() -> Int32? {
        let said = reply.map { $0.utf8.map { Int32($0) } } ?? heard
        guard made < said.count else { return nil }
        defer { made += 1 }
        return said[made]
    }

    func bytes(of token: Int32) -> [UInt8] { [UInt8(token)] }
}

func cancelThisTask() {
    withUnsafeCurrentTask { $0?.cancel() }
}
