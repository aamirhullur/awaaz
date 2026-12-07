import Foundation

nonisolated enum SourceLanguage: Sendable {
    case swift, python, shell, yaml, javascript

    static func of(_ path: String, firstLine: () -> String?) -> SourceLanguage? {
        switch (path as NSString).pathExtension {
        case "swift": return .swift
        case "py": return .python
        case "sh", "bash", "zsh": return .shell
        case "yml", "yaml": return .yaml
        case "js", "mjs": return .javascript
        case "":
            guard let line = firstLine(), line.hasPrefix("#!") else { return nil }
            if line.contains("python") { return .python }
            return line.contains(#/\b(ba|z)?sh\b/#) ? .shell : nil
        default: return nil
        }
    }
}

nonisolated struct ADRPointer: Hashable, Sendable {
    let record: String
    let decision: Int

    var name: String { "ADR \(record) D\(decision)" }
}

nonisolated struct FoundComment: Sendable {
    enum Target: Sendable { case nothing, internalDeclaration, publicAPI }

    let path: String
    let line: Int
    let text: String
    let style: CodeComment.Style
    let trailing: Bool
    let language: SourceLanguage
    var lines = 1
    var target = Target.nothing
    var pinsAction = false

    var inLibrary: Bool {
        let parts = path.split(separator: "/")
        return parts.count > 2 && parts[0] == "Sources" && parts[1].hasPrefix("Awaaz")
            && parts[1] != "Awaaz"
    }

    var pointer: ADRPointer? {
        guard style == .line || style == .hash,
            let match = text.wholeMatch(of: #/(?://|#) ADR (\d{4}) D(\d+)/#),
            let decision = Int(match.2)
        else { return nil }
        return ADRPointer(record: String(match.1), decision: decision)
    }

    var kind: String {
        switch style {
        case .shebang: return "shebang"
        case .block: return "block comment"
        case .docBlock: return "doc block comment"
        case .line, .hash: return trailing ? "trailing comment" : "comment"
        case .doc:
            if trailing { return "trailing doc comment" }
            if !inLibrary { return "doc comment outside a library module" }
            switch target {
            case .nothing: return "doc comment on no declaration"
            case .internalDeclaration: return "doc comment on non-public declaration"
            case .publicAPI: return lines > 1 ? "multi-line doc comment" : "doc comment"
            }
        }
    }

    var report: String { "\(path):\(line) \(kind) \(text)" }
}

nonisolated struct AllowedComment: Sendable {
    let kind: String
    let place: String
    let admits: @Sendable (FoundComment) -> Bool
}

nonisolated struct CommentScan: Sendable {
    let found: [FoundComment]
    let pointers: [FoundComment]
    let entries: [ADRPointer: String]

    var violations: [FoundComment] { CommentRule.violations(found) }

    var unresolved: [String] {
        pointers.filter { $0.pointer.map { entries[$0] == nil } ?? false }
            .map { "\($0.path):\($0.line) ADR pointer to no entry \($0.text)" }
    }

    var orphans: [String] {
        let named = Set(pointers.compactMap(\.pointer))
        return entries.filter { !named.contains($0.key) }
            .map { "\($0.value) ADR entry \($0.key.name) that no pointer names" }.sorted()
    }
}

nonisolated enum CommentRule {
    static let scanned = ["Sources", "Tests", "script", ".github", "Package.swift"]
    static let pointersOnly = [".claude", "Extensions"]
    static let copiedCode = [
        "Sources/AwaazParakeet/FluidAudio/", "Sources/AwaazSpeakers/FluidAudio/",
    ]

    static let allowed: [AllowedComment] = [
        AllowedComment(
            kind: "ADR pointer", place: "any scanned file, whole line or trailing",
            admits: { $0.pointer != nil }),
        AllowedComment(
            kind: "doc comment", place: "one /// line directly on public API in a library module",
            admits: {
                $0.style == .doc && !$0.trailing && $0.inLibrary && $0.lines == 1
                    && $0.target == .publicAPI
            }),
        AllowedComment(
            kind: "copied code", place: copiedCode.joined(separator: ", "),
            admits: { comment in copiedCode.contains { comment.path.hasPrefix($0) } }),
        AllowedComment(
            kind: "swift-tools-version", place: "line 1 of Package.swift",
            admits: {
                $0.path.hasSuffix("Package.swift") && $0.line == 1
                    && $0.text.hasPrefix("// swift-tools-version:")
            }),
        AllowedComment(
            kind: "swift-format-ignore", place: "Swift files",
            admits: {
                $0.language == .swift && $0.style == .line
                    && $0.text.wholeMatch(of: #/\/\/ swift-format-ignore(-file)?(: .+)?/#) != nil
            }),
        AllowedComment(
            kind: "shellcheck", place: "shell scripts",
            admits: { $0.language == .shell && $0.text.hasPrefix("# shellcheck ") }),
        AllowedComment(
            kind: "noqa, type: ignore, pragma", place: "Python scripts",
            admits: {
                $0.language == .python
                    && $0.text.wholeMatch(of: #/# (noqa(: .+)?|type: ignore(\[.*\])?|pragma: .+)/#)
                        != nil
            }),
        // ADR 0014 D110
        AllowedComment(
            kind: "pinned action version", place: "after a pinned uses: line in a workflow",
            admits: {
                $0.path.hasPrefix(".github/workflows/") && $0.pinsAction && $0.trailing
                    && $0.text.wholeMatch(of: #/# v\d+(\.\d+)*/#) != nil
            }),
        AllowedComment(
            kind: "shebang", place: "line 1 of a script", admits: { $0.style == .shebang }),
    ]

    static func violations(_ found: [FoundComment]) -> [FoundComment] {
        found.filter { comment in !allowed.contains { $0.admits(comment) } }
    }

    static func scan(root: URL = SourceScan.root) throws -> CommentScan {
        let found = try scanFiles(scanned, root: root)
        let others = try scanFiles(pointersOnly, root: root)
        return CommentScan(
            found: found, pointers: (found + others).filter { $0.pointer != nil },
            entries: try entries(root: root))
    }

    static func found(in text: String, path: String, language: SourceLanguage) -> [FoundComment] {
        func plain(_ comment: CodeComment) -> FoundComment {
            FoundComment(
                path: path, line: comment.line, text: comment.text, style: comment.style,
                trailing: comment.trailing, language: language)
        }
        switch language {
        case .python: return CommentLexer.python(text).map(plain)
        case .shell: return CommentLexer.shell(text).map(plain)
        case .yaml:
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            return CommentLexer.yaml(text).map { comment in
                var found = plain(comment)
                let code = comment.line <= lines.count ? lines[comment.line - 1] : ""
                found.pinsAction = code.contains(/^\s*(-\s+)?uses:\s+\S+@\S+/)
                return found
            }
        case .javascript: return pointerLines(text, path: path)
        case .swift: break
        }
        let lexed = CommentLexer.swift(text)
        let scopes = scopeHeaders(lexed.code)
        let commentLines = Set(lexed.comments.filter { !$0.trailing }.map(\.line))
        let comments = lexed.comments
        var result: [FoundComment] = []
        var index = 0
        while index < comments.count {
            var comment = plain(comments[index])
            guard comment.style == .doc, !comment.trailing else {
                result.append(comment)
                index += 1
                continue
            }
            var last = index
            while last + 1 < comments.count, comments[last + 1].style == .doc,
                !comments[last + 1].trailing, comments[last + 1].line == comments[last].line + 1
            {
                last += 1
            }
            comment.lines = last - index + 1
            if let declaration = declaration(
                after: comments[last].line, in: lexed.code, skipping: commentLines)
            {
                comment.target =
                    isPublicAPI(declaration.code, in: scopes[declaration.line - 1])
                    ? .publicAPI : .internalDeclaration
            }
            result.append(comment)
            index = last + 1
        }
        return result
    }

    static func pointerLines(_ text: String, path: String) -> [FoundComment] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, line in
            let comment = FoundComment(
                path: path, line: index + 1, text: line.trimmingCharacters(in: .whitespaces),
                style: .line, trailing: false, language: .javascript)
            return comment.pointer == nil ? nil : comment
        }
    }

    private static let introducers: Set<String> = [
        "func", "var", "let", "class", "struct", "enum", "protocol", "extension", "case", "init",
        "subscript", "typealias", "actor", "associatedtype", "macro", "deinit", "operator",
        "precedencegroup",
    ]

    private static let modifiers: Set<String> = [
        "public", "open", "package", "internal", "fileprivate", "private", "set", "final",
        "static", "indirect", "nonisolated", "unsafe", "override", "required", "convenience",
        "mutating", "nonmutating", "lazy", "weak", "unowned", "dynamic", "optional", "prefix",
        "postfix", "infix", "distributed", "consuming", "borrowing",
    ]

    private static func words(of code: String) -> [String] {
        code.replacing(#/@\w+(\([^)]*\))?/#, with: " ").matches(of: #/[A-Za-z_][A-Za-z0-9_]*/#)
            .map { String($0.output) }
    }

    static func isPublicAPI(_ declaration: String, in scope: String) -> Bool {
        let words = words(of: declaration)
        guard let introducer = words.firstIndex(where: introducers.contains) else { return false }
        if words[..<introducer].contains(where: { $0 == "public" || $0 == "open" }) { return true }
        let scopeWords = Self.words(of: scope)
        guard let type = scopeWords.lastIndex(where: introducers.contains) else { return false }
        var start = type
        while start > 0, modifiers.contains(scopeWords[start - 1]) { start -= 1 }
        guard scopeWords[start..<type].contains(where: { $0 == "public" || $0 == "open" }) else {
            return false
        }
        switch scopeWords[type] {
        case "protocol": return true
        case "enum": return words[introducer] == "case"
        case "extension":
            let prefix = Array(words[..<introducer])
            return !prefix.indices.contains { index in
                ["private", "fileprivate", "internal"].contains(prefix[index])
                    && prefix.dropFirst(index + 1).first != "set"
            }
        default: return false
        }
    }

    private static func declaration(
        after line: Int, in code: [String], skipping comments: Set<Int>
    )
        -> (line: Int, code: String)?
    {
        var number = line + 1
        while number <= code.count {
            let text = code[number - 1].trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                guard comments.contains(number) else { return nil }
            } else if text.wholeMatch(of: #/(@\w+(\([^)]*\))?\s*)+/#) == nil {
                return (number, text)
            }
            number += 1
        }
        return nil
    }

    private static func scopeHeaders(_ code: [String]) -> [String] {
        var stack: [String] = []
        var header = ""
        var headers: [String] = []
        for line in code {
            headers.append(stack.last ?? "")
            for character in line {
                switch character {
                case "{":
                    stack.append(header)
                    header = ""
                case "}":
                    _ = stack.popLast()
                    header = ""
                case ";":
                    header = ""
                default:
                    header.append(character)
                }
            }
            header.append(" ")
        }
        return headers
    }

    private static func scanFiles(_ roots: [String], root: URL) throws -> [FoundComment] {
        var found: [FoundComment] = []
        for path in files(in: roots, root: root) {
            let url = root.appending(path: path)
            let text = { try? String(contentsOf: url, encoding: .utf8) }
            guard
                let language = SourceLanguage.of(
                    path, firstLine: { text()?.prefix { $0 != "\n" }.description })
            else { continue }
            found += Self.found(
                in: try String(contentsOf: url, encoding: .utf8), path: path, language: language)
        }
        return found
    }

    private static func files(in roots: [String], root: URL) -> [String] {
        let base = root.path(percentEncoded: false)
        var paths: [String] = []
        for folder in roots {
            let url = root.appending(path: folder)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
                continue
            }
            guard isFolder.boolValue else {
                paths.append(folder)
                continue
            }
            guard
                let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
            else { continue }
            for case let file as URL in walk {
                if file.lastPathComponent == "node_modules" {
                    walk.skipDescendants()
                    continue
                }
                guard !file.hasDirectoryPath else { continue }
                paths.append(
                    String(
                        String(file.path(percentEncoded: false).dropFirst(base.count))
                            .trimmingPrefix("/")))
            }
        }
        return paths.sorted()
    }

    private static func entries(root: URL) throws -> [ADRPointer: String] {
        let folder = root.appending(path: "docs/adr")
        var entries: [ADRPointer: String] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path)
        where name.wholeMatch(of: #/\d{4}-.+\.md/#) != nil {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                guard let match = line.prefixMatch(of: #/### D(\d+)\./#), let number = Int(match.1)
                else { continue }
                entries[ADRPointer(record: String(name.prefix(4)), decision: number)] =
                    "docs/adr/\(name):\(index + 1)"
            }
        }
        return entries
    }
}
