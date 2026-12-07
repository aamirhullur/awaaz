/// Text from another program, made safe to show: no control, format or line breaking character survives but the joiners.
public enum Printable {
    /// The joiners that shape emoji and scripts, the only format characters shown as they are.
    public static let joiners = Set<UInt32>([0x200C, 0x200D])

    /// Whether a scalar is a control, format or line breaking character that is never shown as is.
    public static func hides(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        case .format: !joiners.contains(scalar.value)
        default: false
        }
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
