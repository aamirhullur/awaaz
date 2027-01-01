import AwaazInsert
import Foundation
import os

// ADR 0013 D45
nonisolated struct LandingLog: KeyEventPosting {
    let file: URL
    let pasteboard = PrivateClipboard()

    func post(_ stroke: KeyStroke) throws {
        guard stroke == .commandV else { return }
        let data = pasteboard.contents().items.first?[PasteboardContents.stringType]
        let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
        let line = Data((text.replacing("\n", with: "\\n") + "\n").utf8)
        if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            try Data().write(to: file)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        Logger.app.notice("E2E take landed \(text.count) characters in the landing log")
    }

    static func lines(in file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.map { String($0).replacing("\\n", with: "\n") }
    }
}
