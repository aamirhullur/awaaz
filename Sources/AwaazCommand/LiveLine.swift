enum LiveLine {
    static let ellipsis = "..."

    // ADR 0015 D12
    static func fitting(_ text: String, columns: Int) -> String {
        let flat = text.map { character -> Character in
            let control = character.unicodeScalars.contains {
                $0.properties.generalCategory == .control
            }
            return control || character.isNewline ? " " : character
        }
        let room = max(columns - 1, ellipsis.count + 1)
        let widths = flat.map { $0.isASCII ? 1 : 2 }
        guard widths.reduce(0, +) > room else { return String(flat) }
        var used = ellipsis.count
        var kept = flat.endIndex
        while kept > flat.startIndex, used + widths[kept - 1] <= room {
            kept -= 1
            used += widths[kept]
        }
        return ellipsis + String(flat[kept...])
    }
}
