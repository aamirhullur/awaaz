import AppKit

struct LastTakeSummary: Equatable {
    let header: String
    let firstLine: String

    init(_ row: HistoryRow) {
        self.init(time: row.time, app: row.appName, text: row.finalText)
    }

    // ADR 0010 D53
    init(time: String, app: String?, text: String) {
        if let app, !app.isEmpty {
            header = "Last take, \(time) in \(app)"
        } else {
            header = "Last take, \(time)"
        }
        firstLine = Self.firstLine(of: text)
    }

    static func firstLine(
        of text: String, room: CGFloat = Brand.MenuBar.takeLineWidth,
        width: (String) -> CGFloat = menuWidth
    ) -> String {
        let (line, isWhole) = head(of: text) { width($0) > 2 * room }
        if isWhole, width(line) <= room { return line }
        var words = line.split(separator: " ")
        while words.count > 1 {
            words.removeLast()
            let shown = cut(words)
            if width(shown) <= room { return shown }
        }
        var first = String(words.first ?? "")
        while !first.isEmpty {
            first.removeLast()
            let shown = trimmed(first) + ellipsis
            if width(shown) <= room { return shown }
        }
        return ellipsis
    }

    // ADR 0010 D108
    private static func head(
        of text: String, isPlenty: (String) -> Bool
    ) -> (line: String, isWhole: Bool) {
        var rest = text[...]
        var reach = firstReach
        while true {
            let part = rest.prefix(reach)
            let end = part.firstIndex(where: \.isNewline)
            let line = part[..<(end ?? part.endIndex)].trimmingCharacters(in: .whitespaces)
            if let end {
                if !line.isEmpty { return (line, true) }
                rest = rest[rest.index(after: end)...]
                reach = firstReach
            } else if part.endIndex == rest.endIndex {
                return (line, true)
            } else if isPlenty(cut(line.split(separator: " "))) {
                return (line, false)
            } else {
                reach += reach / 2
            }
        }
    }

    nonisolated static func menuWidth(_ line: String) -> CGFloat {
        (line as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)]).width
    }

    private static func cut(_ words: [Substring]) -> String {
        trimmed(words.joined(separator: " ")) + ellipsis
    }

    private static func trimmed(_ cut: String) -> String {
        var cut = cut
        while let last = cut.last, last.isWhitespace || last.isPunctuation {
            cut.removeLast()
        }
        return cut
    }

    private static let ellipsis = "..."
    private static let firstReach = 32
}
