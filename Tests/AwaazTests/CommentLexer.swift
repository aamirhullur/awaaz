import Foundation

nonisolated struct CodeComment: Equatable, Sendable {
    enum Style: Equatable, Sendable { case line, doc, block, docBlock, hash, shebang }

    let line: Int
    let style: Style
    let text: String
    let trailing: Bool
}

nonisolated struct Lexed: Sendable {
    let comments: [CodeComment]
    let code: [String]
    var text: [String] = []
}

nonisolated enum CommentLexer {
    static func swift(_ text: String) -> Lexed {
        var scanner = Scanner(text)
        scanner.shebang()
        scanner.swiftCode(closing: nil)
        return Lexed(
            comments: scanner.comments, code: scanner.codeLines, text: scanner.uncommentedLines)
    }

    static func python(_ text: String) -> [CodeComment] {
        var scanner = Scanner(text)
        scanner.shebang()
        scanner.pythonCode()
        return scanner.comments
    }

    static func uncommented(_ text: String, language: String) -> String {
        var scanner = Scanner(text)
        scanner.shebang()
        if language == "python" { scanner.pythonCode() } else { scanner.shellCode(closing: nil) }
        return scanner.uncommentedLines.joined(separator: "\n")
    }

    static func shell(_ text: String) -> [CodeComment] {
        var scanner = Scanner(text)
        scanner.shebang()
        scanner.shellCode(closing: nil)
        return scanner.comments
    }

    static func yaml(_ text: String) -> [CodeComment] {
        var comments: [CodeComment] = []
        var block: Int?
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = Array(raw.utf8)
            let indent = line.prefix { $0 == .space }.count
            guard indent < line.count, line[indent...].contains(where: { !$0.isBlank }) else {
                continue
            }
            if let open = block {
                if indent > open { continue }
                block = nil
            }
            let hash = yamlComment(in: line)
            let content = String(decoding: line[..<(hash ?? line.count)], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
            if let hash {
                comments.append(
                    CodeComment(
                        line: index + 1, style: .hash,
                        text: String(decoding: line[hash...], as: UTF8.self)
                            .trimmingCharacters(in: .whitespaces),
                        trailing: !content.isEmpty))
            }
            if content.contains(#/(^|[:\-\s])[|>][+\-]?[0-9]?[+\-]?$/#) {
                block = keyIndent(of: line)
            }
        }
        return comments
    }

    private static func yamlComment(in line: [UInt8]) -> Int? {
        var quote: UInt8?
        var index = 0
        while index < line.count {
            let byte = line[index]
            let previous = index > 0 ? line[index - 1] : UInt8.space
            if let open = quote {
                if byte == .backslash, open == .doubleQuote {
                    index += 1
                } else if byte == open {
                    quote = nil
                }
            } else if byte == .hash, previous.isBlank {
                return index
            } else if byte == .quote || byte == .doubleQuote,
                index == 0 || [.space, .tab, .colon, .comma, .dash].contains(previous)
                    || previous == UInt8(ascii: "[") || previous == UInt8(ascii: "{")
            {
                quote = byte
            }
            index += 1
        }
        return nil
    }

    private static func keyIndent(of line: [UInt8]) -> Int {
        var index = 0
        while index < line.count {
            if line[index] == .space {
                index += 1
            } else if line[index] == .dash, index + 1 < line.count, line[index + 1] == .space {
                index += 2
            } else {
                break
            }
        }
        return index
    }
}

nonisolated private struct Scanner {
    let bytes: [UInt8]
    var blanked: [UInt8]
    var uncommented: [UInt8]
    var index = 0
    var end: Int
    var line = 1
    var codeOnLine = false
    var comments: [CodeComment] = []
    var heredocs: [(word: [UInt8], tabs: Bool)] = []

    static let tripleQuote = String(repeating: "\"", count: 3)

    init(_ text: String) {
        bytes = Array(text.utf8)
        blanked = bytes
        uncommented = bytes
        end = bytes.count
    }

    var codeLines: [String] {
        String(decoding: blanked, as: UTF8.self).components(separatedBy: "\n")
    }

    var uncommentedLines: [String] {
        String(decoding: uncommented, as: UTF8.self).components(separatedBy: "\n")
    }

    func byte(_ offset: Int = 0) -> UInt8? {
        index + offset < end ? bytes[index + offset] : nil
    }

    func has(_ text: String, at offset: Int = 0) -> Bool {
        let wanted = Array(text.utf8)
        let start = index + offset
        return start + wanted.count <= end
            && bytes[start..<start + wanted.count].elementsEqual(wanted)
    }

    func hashes(at offset: Int = 0) -> Int {
        var count = 0
        while byte(offset + count) == .hash { count += 1 }
        return count
    }

    mutating func step(_ count: Int = 1) {
        for _ in 0..<count where index < bytes.count {
            if bytes[index] == .newline {
                line += 1
                codeOnLine = false
            } else if !bytes[index].isBlank {
                codeOnLine = true
            }
            index += 1
        }
    }

    mutating func blank(from start: Int) {
        for position in start..<min(index, bytes.count) where blanked[position] != .newline {
            blanked[position] = .space
        }
    }

    mutating func lineComment(_ style: CodeComment.Style) {
        let start = index
        let trailing = codeOnLine
        while let next = byte(), next != .newline { index += 1 }
        record(style, from: start, trailing: trailing)
    }

    mutating func record(
        _ style: CodeComment.Style, from start: Int, trailing: Bool, line: Int? = nil
    ) {
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        comments.append(
            CodeComment(line: line ?? self.line, style: style, text: text, trailing: trailing))
        blank(from: start)
        for position in start..<min(index, bytes.count) where uncommented[position] != .newline {
            uncommented[position] = .space
        }
    }

    mutating func shebang() {
        if has("#!") { lineComment(.shebang) }
    }

    mutating func swiftCode(closing: UInt8?) {
        var depth = 0
        while let next = byte() {
            switch next {
            case .slash where byte(1) == .slash:
                lineComment(byte(2) == .slash && byte(3) != .slash ? .doc : .line)
            case .slash where byte(1) == .star:
                blockComment()
            case .slash where startsBareRegex():
                regex(hashes: 0)
            case .doubleQuote:
                swiftString(hashes: 0)
            case .hash:
                let count = hashes()
                if byte(count) == .doubleQuote {
                    swiftString(hashes: count)
                } else if byte(count) == .slash {
                    regex(hashes: count)
                } else {
                    step(count)
                }
            case .backtick:
                let start = index
                step()
                while let inner = byte(), inner != .backtick, inner != .newline { step() }
                step()
                blank(from: start)
            case .openParen:
                depth += 1
                step()
            case .closeParen:
                if closing != nil, depth == 0 { return }
                depth -= 1
                step()
            default:
                step()
            }
        }
    }

    func startsBareRegex() -> Bool {
        guard let first = byte(1), !first.isBlank, first != .newline else { return false }
        var back = index - 1
        while back >= 0, bytes[back].isBlank { back -= 1 }
        guard back < 0 || Array("(,:=[{!&|^~?;".utf8).contains(bytes[back]) else { return false }
        var ahead = index + 1
        var inClass = false
        while ahead < bytes.count, bytes[ahead] != .newline {
            switch bytes[ahead] {
            case .backslash: ahead += 1
            case UInt8(ascii: "["): inClass = true
            case UInt8(ascii: "]"): inClass = false
            case .slash where !inClass: return true
            default: break
            }
            ahead += 1
        }
        return false
    }

    mutating func blockComment() {
        let start = index
        let startLine = line
        let trailing = codeOnLine
        let style: CodeComment.Style = byte(2) == .star && byte(3) != .slash ? .docBlock : .block
        var depth = 0
        while byte() != nil {
            if has("/*") {
                depth += 1
                step(2)
            } else if has("*/") {
                depth -= 1
                step(2)
                if depth == 0 { break }
            } else {
                step()
            }
        }
        record(style, from: start, trailing: trailing, line: startLine)
    }

    mutating func swiftString(hashes count: Int) {
        var piece = index
        step(count)
        let multiline = has(Scanner.tripleQuote)
        step(multiline ? 3 : 1)
        let closer =
            Array((multiline ? Scanner.tripleQuote : "\"").utf8)
            + Array(repeating: .hash, count: count)
        while let next = byte() {
            if next == .backslash, hashes(at: 1) >= count {
                if byte(1 + count) == .openParen {
                    step(2 + count)
                    blank(from: piece)
                    swiftCode(closing: .closeParen)
                    step()
                    piece = index
                } else {
                    step(2 + count)
                }
            } else if next == .doubleQuote, has(String(decoding: closer, as: UTF8.self)) {
                step(closer.count)
                break
            } else if next == .newline, !multiline {
                break
            } else {
                step()
            }
        }
        blank(from: piece)
    }

    mutating func regex(hashes count: Int) {
        let start = index
        step(count + 1)
        let closer = "/" + String(repeating: "#", count: count)
        while let next = byte() {
            if next == .backslash {
                step(2)
            } else if has(closer) {
                step(closer.utf8.count)
                break
            } else if next == .newline, count == 0 {
                break
            } else {
                step()
            }
        }
        blank(from: start)
    }

    mutating func pythonCode(field: Bool = false) {
        var depth = 0
        while let next = byte() {
            if next == .hash {
                lineComment(.hash)
            } else if next == .quote || next == .doubleQuote {
                pythonString()
            } else if field, depth == 0, next == .closeBrace || next == .colon {
                return
            } else {
                if Array("([{".utf8).contains(next) { depth += 1 }
                if Array(")]}".utf8).contains(next) { depth -= 1 }
                step()
            }
        }
    }

    func pythonPrefix() -> (fields: Bool, raw: Bool) {
        var start = index
        while start > 0, bytes[start - 1].isWordByte { start -= 1 }
        let prefix = String(decoding: bytes[start..<index], as: UTF8.self).lowercased()
        let fields =
            prefix.count <= 2 && prefix.contains(where: { "ft".contains($0) })
            && prefix.allSatisfy { "rft".contains($0) }
        return (fields, prefix.contains("r"))
    }

    mutating func pythonString() {
        let quote = bytes[index]
        let formats = pythonPrefix()
        let triple = byte(1) == quote && byte(2) == quote
        step(triple ? 3 : 1)
        while let inner = byte() {
            if inner == .backslash, formats.fields, byte(1) == .openBrace {
                step()
            } else if inner == .backslash, formats.fields, !formats.raw,
                byte(1) == UInt8(ascii: "N"), byte(2) == .openBrace
            {
                while let name = byte(), name != .closeBrace, name != .newline { step() }
                step()
            } else if inner == .backslash {
                step(2)
            } else if inner == quote, !triple || (byte(1) == quote && byte(2) == quote) {
                step(triple ? 3 : 1)
                return
            } else if inner == .newline, !triple {
                return
            } else if formats.fields, inner == .openBrace, byte(1) == .openBrace {
                step(2)
            } else if formats.fields, inner == .openBrace {
                step()
                replacementField()
            } else {
                step()
            }
        }
    }

    mutating func replacementField() {
        pythonCode(field: true)
        if byte() == .colon {
            step()
            while let next = byte(), next != .closeBrace {
                step()
                if next == .openBrace { replacementField() }
            }
        }
        step()
    }

    func startsWord() -> Bool {
        index == 0 || Array(" \t\n;|&()<>`".utf8).contains(bytes[index - 1])
    }

    mutating func shellCode(closing: UInt8?) {
        var depth = 0
        while let next = byte() {
            switch next {
            case .newline:
                step()
                heredocBodies()
            case .hash where startsWord():
                lineComment(.hash)
            case .backslash:
                step(2)
            case .quote:
                step()
                while let inner = byte(), inner != .quote { step() }
                step()
            case .doubleQuote:
                doubleQuoted()
            case .dollar where byte(1) == .quote:
                step(2)
                while let inner = byte(), inner != .quote { step(inner == .backslash ? 2 : 1) }
                step()
            case .backtick:
                backticked()
            case UInt8(ascii: "<") where has("<<<"):
                step(3)
            case UInt8(ascii: "<") where has("<<"):
                heredocStart()
            case .openParen:
                depth += 1
                step()
            case .closeParen:
                if closing != nil, depth == 0 { return }
                depth -= 1
                step()
            default:
                step()
            }
        }
    }

    mutating func doubleQuoted() {
        step()
        while let next = byte() {
            if next == .backslash {
                step(2)
            } else if next == .doubleQuote {
                step()
                return
            } else if next == .dollar, byte(1) == .openParen {
                step(2)
                shellCode(closing: .closeParen)
                step()
            } else if next == .backtick {
                backticked()
            } else {
                step()
            }
        }
    }

    mutating func backticked() {
        step()
        var close = index
        while close < end, bytes[close] != .backtick { close += bytes[close] == .backslash ? 2 : 1 }
        let outer = end
        end = min(close, outer)
        shellCode(closing: nil)
        end = outer
        while index < min(close, end) { step() }
        if index == close { step() }
    }

    mutating func heredocStart() {
        step(2)
        let tabs = byte() == .dash
        if tabs { step() }
        while let next = byte(), next.isBlank { step() }
        var word: [UInt8] = []
        if let quote = byte(), quote == .quote || quote == .doubleQuote {
            step()
            while let next = byte(), next != quote, next != .newline {
                word.append(next)
                step()
            }
            step()
        } else {
            if byte() == .backslash { step() }
            while let next = byte(), !next.isBlank, next != .newline, !";&|<>()".utf8.contains(next)
            {
                word.append(next)
                step()
            }
        }
        if !word.isEmpty { heredocs.append((word, tabs)) }
    }

    mutating func heredocBodies() {
        let pending = heredocs
        heredocs = []
        for heredoc in pending {
            while byte() != nil {
                let start = index
                while let next = byte(), next != .newline { index += 1 }
                var text = bytes[start..<index]
                if heredoc.tabs { text = text.drop { $0 == .tab } }
                blank(from: start)
                step()
                if text.elementsEqual(heredoc.word) { break }
            }
        }
    }
}

nonisolated fileprivate extension UInt8 {
    static let newline = UInt8(ascii: "\n")
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let slash = UInt8(ascii: "/")
    static let star = UInt8(ascii: "*")
    static let hash = UInt8(ascii: "#")
    static let quote = UInt8(ascii: "'")
    static let doubleQuote = UInt8(ascii: "\"")
    static let backslash = UInt8(ascii: "\\")
    static let backtick = UInt8(ascii: "`")
    static let openParen = UInt8(ascii: "(")
    static let closeParen = UInt8(ascii: ")")
    static let dollar = UInt8(ascii: "$")
    static let openBrace = UInt8(ascii: "{")
    static let closeBrace = UInt8(ascii: "}")
    static let dash = UInt8(ascii: "-")
    static let colon = UInt8(ascii: ":")
    static let comma = UInt8(ascii: ",")

    var isBlank: Bool { self == .space || self == .tab || self == UInt8(ascii: "\r") }

    var isWordByte: Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(self)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self) || self == UInt8(ascii: "_")
    }
}
