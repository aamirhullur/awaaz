/// Text from another program, made safe to show: no control character or direction override survives.
public enum Printable {
    /// The direction marks and overrides that could reorder what is shown.
    public static let hidden = Set<UInt32>([0x061C, 0x200E, 0x200F]).union(0x202A...0x202E)
        .union(0x2066...0x2069)

    /// Whether a scalar is a control character or a direction mark that is never shown as is.
    public static func hides(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control || hidden.contains(scalar.value)
    }

    // ADR 0015 D17
    /// The text with each hidden scalar as U+FFFD and newlines kept or turned into spaces; tabs stay.
    public static func cleaned(_ text: String, keepingLines: Bool) -> String {
        var shown = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\n": shown.append(keepingLines ? scalar : " ")
            case "\t": shown.append(scalar)
            case _ where hides(scalar): shown.append("\u{FFFD}")
            default: shown.append(scalar)
            }
        }
        return String(shown)
    }
}
