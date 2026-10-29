import AppKit

/// The menu's Last take section in words: a header with the take's time and app, and the first
/// line of its text short enough for a menu item.
struct LastTakeSummary: Equatable {
    /// `Last take, 09:38 in Mail`, or without the app when the take could not tell.
    let header: String
    /// The text's first line, cut at a word with three periods once it is wider than the menu.
    let firstLine: String

    init(_ row: HistoryRow) {
        self.init(time: row.time, app: row.appName, text: row.finalText)
    }

    /// `fits` says whether a candidate line is short enough; the app measures it at the menu
    /// font against `Brand.MenuBar.takeLineWidth`, so the menu stays as wide as the mockup
    /// whatever the words are.
    init(time: String, app: String?, text: String, fits: (String) -> Bool = fitsTheMenu) {
        if let app, !app.isEmpty {
            header = "Last take, \(time) in \(app)"
        } else {
            header = "Last take, \(time)"
        }
        firstLine = Self.firstLine(of: text, fits: fits)
    }

    /// The first line with words on it, trimmed, then cut back a word at a time until it fits
    /// with the three periods; a first word too wide on its own is cut by character.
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

    /// Whether a line drawn at the menu font stays inside the take line's width.
    nonisolated static func fitsTheMenu(_ line: String) -> Bool {
        let width = (line as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)])
            .width
        return width <= Brand.MenuBar.takeLineWidth
    }

    /// Without the whitespace and punctuation a cut leaves at the end, so the periods follow a
    /// word.
    private static func trimmed(_ cut: String) -> String {
        var cut = cut
        while let last = cut.last, last.isWhitespace || last.isPunctuation {
            cut.removeLast()
        }
        return cut
    }

    private static let ellipsis = "..."
}
