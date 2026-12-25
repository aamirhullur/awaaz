import Foundation
import os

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

    // ADR 0013 D357
    static func regex(_ pattern: String) -> Regex<AnyRegexOutput> {
        let cache = Thread.current.threadDictionary
        let key = "SourceScan.regex " + pattern
        if let known = cache[key] as? Regex<AnyRegexOutput> { return known }
        // swift-format-ignore: NeverUseForceTry
        let made = try! Regex(pattern).wordBoundaryKind(.simple)
        cache[key] = made
        return made
    }

    static let modules =
        "Swift|Foundation|Darwin|Glibc|Dispatch|os|OSLog|AVFoundation|AVFAudio|CoreAudio|AudioToolbox|ApplicationServices|Network|Security|CoreFoundation|AppKit|SwiftUI|CoreML"

    // ADR 0013 D353
    static func name(_ names: String) -> String {
        #"(?:^|[^\w.])(?:(?:\#(modules))\s*\.\s*)?(?:\#(names))\b"#
    }

    struct Statement: Equatable, Sendable {
        let line: Int
        let offset: Int
        let code: String
        let text: String
    }

    // ADR 0013 D353
    static let read = OSAllocatedUnfairLock<[String: [Statement]]>(initialState: [:])

    // ADR 0013 D357
    static func statements(of source: String) -> [Statement] {
        if let known = read.withLock({ $0[source] }) { return known }
        let found = split(source)
        read.withLock { $0[source] = found }
        return found
    }

    static func split(_ source: String) -> [Statement] {
        let lexed = CommentLexer.swift(source)
        let code = lexed.code
        let text = lexed.text.count == code.count ? lexed.text : code
        var starts: [Int] = []
        var running = 0
        for line in code {
            starts.append(running)
            running += line.utf8.count + 1
        }
        var found: [Statement] = []
        var index = 0
        while index < code.count {
            let first = index
            var depth = 0
            var joined: (code: String, text: String) = ("", "")
            while true {
                let piece = code[index].trimmingCharacters(in: .whitespaces)
                let pieceText = text[index].trimmingCharacters(in: .whitespaces)
                let glue = joins(after: joined.code, before: piece) ? "" : " "
                joined.code += joined.code.isEmpty ? piece : glue + piece
                joined.text += joined.text.isEmpty ? pieceText : glue + pieceText
                for byte in piece.utf8 {
                    if byte == UInt8(ascii: "(") || byte == UInt8(ascii: "[") { depth += 1 }
                    if byte == UInt8(ascii: ")") || byte == UInt8(ascii: "]") { depth -= 1 }
                }
                index += 1
                guard index < code.count else { break }
                let next = code[index].trimmingCharacters(in: .whitespaces)
                guard depth > 0 || continues(joined.code, into: next) else { break }
            }
            guard !joined.code.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            found.append(
                Statement(
                    line: first + 1, offset: starts[first], code: tidy(joined.code),
                    text: tidy(joined.text)))
        }
        return found
    }

    static func continues(_ statement: String, into next: String) -> Bool {
        guard !next.isEmpty else { return false }
        let ending = ["(", "[", ",", ".", "=", "&&", "||", "+", "->"]
        let starting = [".", "?.", "&&", "||", "? ", ": ", "->", ")", "]", "+ "]
        return ending.contains { statement.hasSuffix($0) }
            || starting.contains { next.hasPrefix($0) && !next.hasPrefix("..") }
            || (statement.hasPrefix("guard ") && !statement.contains(" else ")
                && (next.hasPrefix("else ") || next.hasPrefix("else{")))
    }

    static func joins(after statement: String, before next: String) -> Bool {
        statement.hasSuffix("(") || statement.hasSuffix("[") || next.hasPrefix(".")
            || next.hasPrefix("?.") || next.hasPrefix(")") || next.hasPrefix("]")
            || next.hasPrefix(",")
    }

    static func tidy(_ text: String) -> String {
        text.replacing(#/\s+/#, with: " ").trimmingCharacters(in: .whitespaces)
    }

    struct Review: Sendable {
        let texts: [String]
        let why: String

        init(_ texts: [String], _ why: String) {
            self.texts = texts
            self.why = why
        }
    }

    // ADR 0013 D353
    static func differences(
        _ found: [String: [String]], _ reviewed: [String: Review], rule: String, list: String
    ) -> [String] {
        var messages: [String] = []
        for file in Set(found.keys).union(reviewed.keys).sorted() {
            var left = reviewed[file]?.texts ?? []
            for text in found[file] ?? [] {
                if let match = left.firstIndex(of: text) {
                    left.remove(at: match)
                } else {
                    messages.append(
                        "\(file): \(text)\n  is not reviewed; \(rule), or review it in \(list)")
                }
            }
            for text in left {
                messages.append(
                    "\(file): \(text)\n  is listed in \(list) but no longer found; remove it")
            }
        }
        return messages
    }

    static func closing(_ code: [UInt8], from open: Int) -> Int {
        let pairs: [UInt8: UInt8] = [
            UInt8(ascii: "("): UInt8(ascii: ")"), UInt8(ascii: "{"): UInt8(ascii: "}"),
        ]
        guard let close = pairs[code[open]] else { return open }
        var depth = 0
        for position in open..<code.count {
            if code[position] == code[open] { depth += 1 }
            if code[position] == close { depth -= 1 }
            if depth == 0 { return position }
        }
        return code.count - 1
    }

    static func openBraces(at offset: Int, in code: String) -> [Int] {
        let bytes = Array(code.utf8)
        var open: [Int] = []
        for position in 0..<min(offset, bytes.count) {
            if bytes[position] == UInt8(ascii: "{") { open.append(position) }
            if bytes[position] == UInt8(ascii: "}") { _ = open.popLast() }
        }
        return open
    }

    static func testFiles(under folder: String = "") -> [String] {
        let root = tests.path(percentEncoded: false)
        guard let files = FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil)
        else { return [] }
        return files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            String(String($0.path(percentEncoded: false).dropFirst(root.count)).trimmingPrefix("/"))
        }.filter { folder.isEmpty || $0.hasPrefix(folder + "/") }
    }

    static func testText(of file: String) throws -> String {
        try String(contentsOf: tests.appending(path: file), encoding: .utf8)
    }

    static let lexed = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    // ADR 0013 D357
    static func code(_ text: String) -> String {
        if let known = lexed.withLock({ $0[text] }) { return known }
        let code = CommentLexer.swift(text).code.joined(separator: "\n")
        lexed.withLock { $0[text] = code }
        return code
    }

    static func headers(around offset: Int, in code: String) -> [String] {
        let bytes = Array(code.utf8)
        var open: [Int] = []
        for position in 0..<min(offset, bytes.count) {
            if bytes[position] == UInt8(ascii: "{") { open.append(position) }
            if bytes[position] == UInt8(ascii: "}") { _ = open.popLast() }
        }
        let stops: Set<UInt8> = [UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: ";")]
        return open.reversed().map { brace in
            var start = brace
            while start > 0, !stops.contains(bytes[start - 1]) { start -= 1 }
            return String(decoding: bytes[start..<brace], as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func offsets(of pattern: Regex<AnyRegexOutput>, in code: String) -> [Int] {
        code.matches(of: pattern).map {
            code.utf8.distance(from: code.startIndex, to: $0.range.lowerBound)
        }
    }
}
