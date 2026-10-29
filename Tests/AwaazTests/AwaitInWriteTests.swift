import Foundation
import Testing

/// No write that awaits in the middle. `sessions[id]?.flag = await value` opens the session's
/// dictionary entry, then suspends with it open; anything the main actor runs meanwhile that
/// writes the same entry is overwritten by a stale copy when the await returns, and a string or
/// array that copy holds may already be freed. That crashed Awaaz Dev every 10 to 20 takes on
/// 2026-10-04. Await into a local, then write.
/// Off the main actor, as every scan of the sources: one takes many seconds in a debug build on
/// a loaded Mac, and every main actor test beside it would wait that long.
@Suite nonisolated struct AwaitInWriteTests {
    /// Made at each use: a regex is not Sendable, so a nonisolated suite cannot keep one.
    static var pattern: Regex<AnyRegexOutput> {
        try! Regex(#"(\?\.|\])[\w.]*\s*(=|\+=|\.append\(|\.insert\()\s*(try\s+)?await\b"#)
    }

    @Test func noWriteAwaitsInTheMiddle() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources")
        let files = try #require(
            FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var found: [String] = []
        let pattern = Self.pattern
        for case let file as URL in files where file.pathExtension == "swift" {
            // A file with no match anywhere is passed over in one search, and lines are split
            // by Foundation: line by line with Swift's own split, the scan took 30 s.
            let text = try String(contentsOf: file, encoding: .utf8)
            guard text.contains(pattern) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), code.contains(pattern) else { continue }
                found.append("\(file.lastPathComponent):\(index + 1)")
            }
        }
        #expect(found.isEmpty, "await into a local first: \(found.joined(separator: ", "))")
    }
}
