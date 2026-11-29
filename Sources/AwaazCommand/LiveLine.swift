enum LiveLine {
    static let ellipsis = "..."

    // ADR 0015 D12
    static func fitting(_ text: String, columns: Int) -> String {
        let flat = text.map { character -> Character in
            let hidden = character.unicodeScalars.contains {
                [.control, .format].contains($0.properties.generalCategory)
            }
            return hidden || character.isNewline ? " " : character
        }
        let room = max(columns - 1, 0)
        let widths = flat.map { $0.isASCII ? 1 : 2 }
        guard widths.reduce(0, +) > room else { return String(flat) }
        let marker = room > ellipsis.count ? ellipsis : ""
        var used = marker.count
        var kept = flat.endIndex
        while kept > flat.startIndex, used + widths[kept - 1] <= room {
            kept -= 1
            used += widths[kept]
        }
        return marker + String(flat[kept...])
    }
}
