import Foundation
import Testing

// ADR 0012 D42
@Suite(.scan) nonisolated struct AwaitInWriteTests {
    // ADR 0013 D222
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
            // ADR 0013 D223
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
