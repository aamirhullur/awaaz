import AwaazCore
import AwaazWriting
import Foundation

struct Input: Decodable {
    var text: String
    var words: [String]?
    var replacements: [Replacement]?
    var snippets: [Snippet]?
    var mode: String?
    var locale: String?

    var takeMode: TakeMode { mode == "raw" ? .raw : .dictate }
    var place: Locale { Locale(identifier: locale ?? "en_US") }
}

/// The rules as TextRules builds them and the passes as TakeCoordinator runs them for a take.
struct TakeShaper {
    let shaper: Shaper
    let dictionary: DictionaryMatcher?

    init(_ input: Input) {
        let replacements = input.replacements ?? []
        let snippets = input.snippets ?? []
        shaper = Shaper(replacements: replacements, snippets: snippets)
        dictionary =
            DictionaryMatcher.applies(to: input.place)
            ? DictionaryMatcher(
                words: input.words ?? [], replacements: replacements,
                holding: replacements.map(\.spoken) + snippets.map(\.trigger)) : nil
    }

    func shape(_ input: Input) -> ShapedText {
        let shaped = shaper.shapedWithProvenance(
            input.text, mode: input.takeMode, locale: input.place, dictionary: dictionary)
        return SpokenLists.laidOut(shaped, mode: input.takeMode, locale: input.place) ?? shaped
    }
}

func inputs(_ path: String) throws -> [Input] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map {
        try JSONDecoder().decode(Input.self, from: Data($0.utf8))
    }
}

func shape(_ path: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    for input in try inputs(path) {
        let line = try encoder.encode(TakeShaper(input).shape(input))
        print(String(decoding: line, as: UTF8.self))
    }
}

func shapeTime(_ path: String, repeats: Int) throws {
    let all = try inputs(path)
    let shapers = all.map(TakeShaper.init)
    var total = 0
    let shaped = milliseconds {
        for _ in 0..<repeats {
            for (shaper, input) in zip(shapers, all) { total += shaper.shape(input).text.utf8.count }
        }
    }
    let whole = milliseconds {
        for _ in 0..<repeats {
            for input in all { total += TakeShaper(input).shape(input).text.utf8.count }
        }
    }
    let count = Double(repeats * all.count)
    print("inputs \(all.count) repeats \(repeats)")
    print("shape_ns \(Int(shaped * 1e6 / count))")
    print("build_and_shape_ns \(Int(whole * 1e6 / count))")
    print("checksum \(total)")
}
