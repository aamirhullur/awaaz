import AwaazCore
import AwaazStore
import CryptoKit
import Foundation

private let words = [
    "the", "a", "of", "to", "and", "in", "that", "we", "is", "it", "for", "on", "with", "as",
    "this", "at", "meeting", "report", "window", "server", "budget", "river", "garden", "engine",
    "letter", "paper", "market", "summer", "winter", "bridge", "signal", "number", "please", "send",
    "write", "check", "review", "update", "schedule", "remember", "finish", "start", "change",
    "move", "open", "close", "build", "test", "tomorrow", "today", "yesterday", "morning",
    "evening", "quickly", "slowly", "again", "never", "always", "maybe", "about", "before", "after",
    "under", "over",
]
private let apps = [
    ("com.apple.Notes", "Notes"), ("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"),
    ("com.apple.TextEdit", "TextEdit"),
]
private let start = 1_758_307_200.0

/// Take `i` of blood/store-bench/takes.blood, drawn in the same order.
private func take(_ i: Int, _ dice: inout Dice) -> TakeRecord {
    let high = (dice.next() & 0xFFFF_FFFF_FFFF_0FFF) | 0x4000
    let low = (dice.next() & 0x3FFF_FFFF_FFFF_FFFF) | 0x8000_0000_0000_0000
    var bytes = [UInt8]()
    for half in [high, low] {
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: half >> UInt64(shift)))
        }
    }
    let id = bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    let count = 5 + Int(dice.next() % 36)
    let raw = (0..<count).map { _ in words[Int(dice.next() & 63)] }.joined(separator: " ")
    let app = apps[Int(dice.next() & 3)]
    let levels = (0..<count * 5).map { _ in UInt8(dice.next() >> 56) }
    return TakeRecord(
        id: id, startedAt: Date(timeIntervalSince1970: start + Double(i) * 60),
        durationMs: count * 400, rawText: raw,
        finalText: raw.prefix(1).uppercased() + raw.dropFirst() + ".", mode: .dictate,
        appBundleID: app.0, appName: app.1, windowTitle: "Untitled", levels: levels,
        microphone: "MacBook Pro Microphone", microphoneTransport: "builtIn")
}

private func digest(_ takes: [TakeRecord]) -> UInt64 {
    var h: UInt64 = 0xCBF2_9CE4_8422_2325
    func fold(_ bytes: some Sequence<UInt8>) {
        for b in bytes { h = (h ^ UInt64(b)) &* 0x100_0000_01B3 }
    }
    for take in takes {
        fold(take.id.uuidString.utf8)
        fold(take.rawText.utf8)
        fold(take.finalText.utf8)
        fold(take.levels)
    }
    return h
}

private func line(_ name: String, _ ms: Double) { print("\(name)\t\(ms) ms") }
private func middle(_ times: [Double]) -> Double { times.sorted()[times.count / 2] }

/// What blood/store-bench measures, over the app's own store.
func store(count: Int, in folder: String) async throws {
    let root = URL(filePath: folder, directoryHint: .isDirectory)
    let custody = InMemoryKeyCustody(
        key: DataKey(bytes: SymmetricKey(data: Data(repeating: 7, count: 32))))
    let one = root.appending(path: "one")
    if !FileManager.default.fileExists(atPath: one.path(percentEncoded: false)) {
        var dice = Dice(state: 1)
        var takes: [TakeRecord] = []
        line("make the takes", milliseconds { for i in 0..<count { takes.append(take(i, &dice)) } })
        print("digest\t\(digest(takes))")
        var made: TakeStore!
        line("make a store", try milliseconds { made = try TakeStore(directory: one, custody: custody) })
        line(
            "insert, a commit each",
            try milliseconds { for take in takes { try made.save(take, audioData: nil) } })
        try made.close()
        let all = try TakeStore(directory: root.appending(path: "all"), custody: custody)
        let bulk = takes.map { (record: $0, audio: Data?.none) }
        line("insert, one commit", try milliseconds { try all.restore(bulk) })
        try all.close()
    }
    var opens: [Double] = []
    for _ in 0..<15 {
        var again: TakeStore!
        opens.append(try milliseconds { again = try TakeStore(directory: one, custody: custody) })
        try again.close()
    }
    line("open", middle(opens))
    let kept = try TakeStore(directory: one, custody: custody)
    let far = Date(timeIntervalSince1970: start + Double(count) * 60)
    for (name, query) in [
        ("search, a word in most", "river"), ("search, in the last words", "River garden"),
        ("search, in none", "quzz"),
    ] {
        var times: [Double] = []
        var found = 0
        for _ in 0..<15 {
            times.append(
                try await milliseconds {
                    found = try await kept.takes(matching: query, limit: 200, before: far).count
                })
        }
        line(name, middle(times))
        print("found\t\(found)")
    }
    var pages: [Double] = []
    var stats: [Double] = []
    for _ in 0..<15 {
        pages.append(try milliseconds { _ = try kept.takes(limit: 100) })
        stats.append(
            try milliseconds {
                _ = try kept.stats(from: Date(timeIntervalSince1970: start), to: far)
            })
    }
    line("the newest 100", middle(pages))
    line("statistics of all", middle(stats))
    var exported: URL!
    let took = try milliseconds {
        exported = try Exporter(store: kept).exportAll(to: root.appending(path: "export"))
    }
    line("export", took)
    let json = exported.appending(path: "takes.json").path(percentEncoded: false)
    if let size = try? FileManager.default.attributesOfItem(atPath: json)[.size] {
        print("exported bytes\t\(size)")
    }
    try kept.close()
}
