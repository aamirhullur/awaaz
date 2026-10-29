import Foundation

/// Counts lines of code under Sources that match a pattern, by file relative to Sources, for
/// the tests that make every risky call a reviewed one. Comment lines never count. Off the main
/// actor, so a scan never holds up the main actor tests running beside it.
nonisolated enum SourceScan {
    static let sources = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources")

    /// How many lines of each file under `folder` (relative to Sources, every file when empty)
    /// match `pattern` and pass `keep`.
    static func count(
        _ pattern: Regex<AnyRegexOutput>, in folder: String = "",
        keeping keep: (String) -> Bool = { _ in true }
    ) throws -> [String: Int] {
        let root = sources.path(percentEncoded: false)
        guard
            let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        else { return [:] }
        var found: [String: Int] = [:]
        for case let file as URL in files where file.pathExtension == "swift" {
            let relative = String(
                String(file.path(percentEncoded: false).dropFirst(root.count)).trimmingPrefix("/"))
            guard folder.isEmpty || relative.hasPrefix(folder + "/") else { continue }
            // A file with no match anywhere is passed over in one search, and lines are split by
            // Foundation, many times faster than Swift's own split in a debug build.
            let text = try String(contentsOf: file, encoding: .utf8)
            guard text.contains(pattern) else { continue }
            for line in text.components(separatedBy: "\n") {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), code.contains(pattern), keep(code) else { continue }
                found[relative, default: 0] += 1
            }
        }
        return found
    }

    /// The text of a file, relative to Sources.
    static func text(of file: String) throws -> String {
        try String(contentsOf: sources.appending(path: file), encoding: .utf8)
    }
}
