import Foundation

// ADR 0013 D235
nonisolated enum SourceScan {
    static let root = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let sources = root.appending(path: "Sources")
    static let tests = root.appending(path: "Tests")

    static func count(
        _ pattern: Regex<AnyRegexOutput>, in folder: String = "", under tree: URL = sources,
        keeping keep: (String) -> Bool = { _ in true }
    ) throws -> [String: Int] {
        let root = tree.path(percentEncoded: false)
        guard
            let files = FileManager.default.enumerator(at: tree, includingPropertiesForKeys: nil)
        else { return [:] }
        var found: [String: Int] = [:]
        for case let file as URL in files where file.pathExtension == "swift" {
            let relative = String(
                String(file.path(percentEncoded: false).dropFirst(root.count)).trimmingPrefix("/"))
            guard folder.isEmpty || relative.hasPrefix(folder + "/") else { continue }
            // ADR 0013 D236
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

    static func files() -> [String] {
        let root = sources.path(percentEncoded: false)
        guard
            let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        else { return [] }
        return files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            String(String($0.path(percentEncoded: false).dropFirst(root.count)).trimmingPrefix("/"))
        }
    }

    static func text(of file: String) throws -> String {
        try String(contentsOf: sources.appending(path: file), encoding: .utf8)
    }
}
