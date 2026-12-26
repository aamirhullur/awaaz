import AppKit

struct LastTakeSummary: Equatable {
    let header: String
    let firstLine: String

    init(_ row: HistoryRow) {
        BenchCount.hit("LastTakeSummary.init")
        self.init(time: row.time, app: row.appName, text: row.finalText)
    }

    // ADR 0010 D53
    init(time: String, app: String?, text: String, fits: (String) -> Bool = fitsTheMenu) {
        if let app, !app.isEmpty {
            header = "Last take, \(time) in \(app)"
        } else {
            header = "Last take, \(time)"
        }
        firstLine = Self.firstLine(of: text, fits: fits)
    }

    static func firstLine(of text: String, fits: (String) -> Bool) -> String {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard !fits(line) else { return line }
        var words = line.split(separator: " ").map(String.init)
        while words.count > 1 {
            words.removeLast()
            let cut = trimmed(words.joined(separator: " ")) + ellipsis
            if fits(cut) { return cut }
        }
        var cut = words.first ?? ""
        while !cut.isEmpty {
            cut.removeLast()
            if fits(trimmed(cut) + ellipsis) { return trimmed(cut) + ellipsis }
        }
        return ellipsis
    }

    nonisolated static func fitsTheMenu(_ line: String) -> Bool {
        let width = (line as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)])
            .width
        return width <= Brand.MenuBar.takeLineWidth
    }

    private static func trimmed(_ cut: String) -> String {
        var cut = cut
        while let last = cut.last, last.isWhitespace || last.isPunctuation {
            cut.removeLast()
        }
        return cut
    }

    private static let ellipsis = "..."
}
