import Foundation

// ADR 0008 D159
struct NumberSpeller {
    private let make: () -> NumberFormatter
    private var formatter: NumberFormatter?

    init(make: @escaping () -> NumberFormatter = NumberSpeller.english) {
        self.make = make
    }

    // ADR 0008 D54
    mutating func spoken(_ letters: String) -> String {
        guard letters.contains(where: { $0.isASCII && $0.isWholeNumber }) else {
            return letters
        }
        let formatter = self.formatter ?? make()
        self.formatter = formatter
        var result = ""
        var digits = ""
        func flush() {
            guard !digits.isEmpty else { return }
            let said = Int(digits).flatMap { formatter.string(from: NSNumber(value: $0)) }
            result += said.map { $0.filter(\.isLetter) } ?? digits
            digits = ""
        }
        for character in letters {
            if character.isASCII, character.isWholeNumber {
                digits.append(character)
            } else {
                flush()
                result.append(character)
            }
        }
        flush()
        return result
    }

    static func english() -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .spellOut
        return formatter
    }
}
