import AwaazCore
import AwaazWriting
import Foundation

/// A stored take as `--export-takes` writes it, with only what the replay reads.
struct Take: Decodable {
    struct Mode: Decodable {
        let kind: String
    }

    let id: String
    let rawText: String?
    let mode: Mode
}

/// The part of an `--export-vocabulary` file a take's text goes through.
struct Words: Decodable {
    let words: [String]
    let replacements: [Replacement]
    let snippets: [Snippet]
}

/// One take's text as the dictionary and the rules write it.
struct Line: Encodable {
    let id: String
    let text: String
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: dictionary-replay <folder>\n".utf8))
    exit(2)
}
let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let decoder = JSONDecoder()
let takes = try decoder.decode(
    [Take].self, from: Data(contentsOf: folder.appending(path: "takes.json")))
let words = try decoder.decode(
    Words.self, from: Data(contentsOf: folder.appending(path: "vocabulary.json")))
let started = ContinuousClock.now
let matcher = DictionaryMatcher(words: words.words, replacements: words.replacements)
let shaper = Shaper(replacements: words.replacements, snippets: words.snippets)
let encoder = JSONEncoder()
encoder.outputFormatting = .sortedKeys
var out = Data()
var replayed = 0
for take in takes where take.mode.kind == "dictate" {
    guard let raw = take.rawText, !raw.isEmpty else { continue }
    let text = shaper.shape(matcher.correct(raw), mode: .dictate)
    out += try encoder.encode(Line(id: take.id, text: text)) + Data("\n".utf8)
    replayed += 1
}
try out.write(to: folder.appending(path: "replay.jsonl"), options: .atomic)
print("replayed \(replayed) dictate takes in \(ContinuousClock.now - started)")
