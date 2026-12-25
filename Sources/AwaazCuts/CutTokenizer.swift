import Foundation

// ADR 0019 D3
struct CutTokenizer: Sendable {
    enum TokenizerError: Error, Equatable {
        case unreadable(String)
        case unsupported(String)
        case missingByte
        case missingSpecialToken(String)
    }

    struct Line: Equatable, Sendable {
        let ids: [Int32]
        let firstTokens: [Int?]
    }

    private struct File: Decodable {
        let addedTokens: [AddedToken]?
        let normalizer: Typed?
        let preTokenizer: PreTokenizer?
        let model: Model

        enum CodingKeys: String, CodingKey {
            case addedTokens = "added_tokens"
            case normalizer
            case preTokenizer = "pre_tokenizer"
            case model
        }
    }

    private struct AddedToken: Decodable {
        let id: Int32
        let content: String
    }

    private struct Typed: Decodable {
        let type: String
    }

    private struct PreTokenizer: Decodable {
        let type: String
        let addPrefixSpace: Bool?
        let useRegex: Bool?

        enum CodingKeys: String, CodingKey {
            case type
            case addPrefixSpace = "add_prefix_space"
            case useRegex = "use_regex"
        }
    }

    private struct Model: Decodable {
        let type: String
        let vocab: [String: Int32]
        let merges: [Merge]
    }

    private enum Merge: Decodable {
        case pair(String, String)
        case joined(String)

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let pair = try? container.decode([String].self), pair.count == 2 {
                self = .pair(pair[0], pair[1])
            } else {
                self = .joined(try container.decode(String.self))
            }
        }

        var sides: (String, String)? {
            switch self {
            case .pair(let left, let right):
                return (left, right)
            case .joined(let joined):
                guard let space = joined.firstIndex(of: " ") else { return nil }
                return (String(joined[..<space]), String(joined[joined.index(after: space)...]))
            }
        }
    }

    private struct Merged: Sendable {
        let rank: Int
        let id: Int32
    }

    private static let byteCharacters: [Character] = {
        var characters: [Character] = []
        var next: UInt32 = 256
        for byte in 0..<256 {
            let printable =
                (0x21...0x7E).contains(byte) || (0xA1...0xAC).contains(byte)
                || (0xAE...0xFF).contains(byte)
            let scalar = printable ? UInt32(byte) : next
            if !printable { next += 1 }
            characters.append(Character(Unicode.Scalar(scalar) ?? " "))
        }
        return characters
    }()

    private let merges: [UInt64: Merged]
    private let byteIDs: [Int32?]
    private let space: Int32?
    let addedTokens: [(content: String, id: Int32)]
    private let addedStarts: Set<UInt8>
    let cls: Int32
    let sep: Int32

    init(json data: Data) throws {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw TokenizerError.unreadable(String(describing: error))
        }
        guard file.model.type == "BPE" else { throw TokenizerError.unsupported("model") }
        if let normalizer = file.normalizer, normalizer.type != "NFC" {
            throw TokenizerError.unsupported("normalizer")
        }
        guard let pre = file.preTokenizer, pre.type == "ByteLevel",
            pre.addPrefixSpace != true, pre.useRegex != false
        else { throw TokenizerError.unsupported("pre-tokenizer") }

        let vocab = file.model.vocab
        // ADR 0019 D3
        let byteIDs = Self.byteCharacters.map { vocab[String($0)] }
        for byte in 0..<256 where byteIDs[byte] == nil && Self.inUTF8(byte) {
            throw TokenizerError.missingByte
        }
        var merges: [UInt64: Merged] = [:]
        merges.reserveCapacity(file.model.merges.count)
        for (rank, merge) in file.model.merges.enumerated() {
            guard let (left, right) = merge.sides, let leftID = vocab[left],
                let rightID = vocab[right], let id = vocab[left + right]
            else { continue }
            let key = Self.key(leftID, rightID)
            if merges[key] == nil { merges[key] = Merged(rank: rank, id: id) }
        }
        let added = file.addedTokens ?? []
        func special(_ name: String) throws -> Int32 {
            guard let token = added.first(where: { $0.content == name }) else {
                throw TokenizerError.missingSpecialToken(name)
            }
            return token.id
        }
        cls = try special("[CLS]")
        sep = try special("[SEP]")
        // ADR 0019 D3
        addedTokens =
            added
            .filter { $0.content.contains { !$0.isWhitespace } }
            .map { (content: $0.content, id: $0.id) }
            .sorted { $0.content.utf8.count > $1.content.utf8.count }
        addedStarts = Set(
            addedTokens.compactMap { $0.content.precomposedStringWithCanonicalMapping.utf8.first })
        self.merges = merges
        self.byteIDs = byteIDs
        space = byteIDs[0x20]
    }

    // ADR 0019 D4
    func line(_ words: [String]) -> Line {
        line(encoded: words.indices.map { encode(words[$0], spaced: $0 > 0) })
    }

    func line(encoded words: [[Int32]]) -> Line {
        var ids: [Int32] = [cls]
        var firstTokens = [Int?](repeating: nil, count: words.count)
        for (index, tokens) in words.enumerated() {
            if let first = tokens.firstIndex(where: { $0 != space }) {
                firstTokens[index] = ids.count + first
            }
            ids.append(contentsOf: tokens)
        }
        ids.append(sep)
        return Line(ids: ids, firstTokens: firstTokens)
    }

    // ADR 0019 D3
    func encode(_ word: String, spaced: Bool) -> [Int32] {
        var rest = Substring((spaced ? " " : "") + word.precomposedStringWithCanonicalMapping)
        var ids: [Int32] = []
        while rest.utf8.contains(where: addedStarts.contains) {
            var best: (range: Range<Substring.Index>, id: Int32)?
            for (content, id) in addedTokens {
                guard let range = rest.range(of: content) else { continue }
                if best.map({ range.lowerBound < $0.range.lowerBound }) ?? true {
                    best = (range, id)
                }
            }
            guard let match = best else { break }
            encodeText(rest[..<match.range.lowerBound], into: &ids)
            ids.append(match.id)
            rest = rest[match.range.upperBound...]
        }
        encodeText(rest, into: &ids)
        return ids
    }

    private func encodeText(_ text: Substring, into ids: inout [Int32]) {
        for piece in Self.pieces(of: text) { encodePiece(piece, into: &ids) }
    }

    private enum Kind {
        case blank, letter, number, other

        init(_ scalar: Unicode.Scalar) {
            switch scalar {
            case "a"..."z", "A"..."Z": self = .letter
            case "0"..."9": self = .number
            case _ where scalar.properties.isWhitespace: self = .blank
            default:
                switch scalar.properties.generalCategory {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter,
                    .otherLetter:
                    self = .letter
                case .decimalNumber, .letterNumber, .otherNumber: self = .number
                default: self = .other
                }
            }
        }
    }

    private static let contractions = ["s", "t", "re", "ve", "m", "ll", "d"].map(\.unicodeScalars)

    // ADR 0019 D3
    static func pieces(of text: Substring) -> [Substring] {
        var pieces: [Substring] = []
        var rest = text.unicodeScalars
        while !rest.isEmpty {
            let end = firstPieceEnd(in: rest)
            pieces.append(Substring(rest[..<end]))
            rest = rest[end...]
        }
        return pieces
    }

    private static func firstPieceEnd(
        in text: Substring.UnicodeScalarView
    ) -> Substring.UnicodeScalarView.Index {
        let second = text.index(after: text.startIndex)
        if text.first == "'",
            let ending = contractions.first(where: { text[second...].starts(with: $0) })
        {
            return text.index(second, offsetBy: ending.count)
        }
        let isLed = text.first == " " && second < text.endIndex && Kind(text[second]) != .blank
        let body = text[(isLed ? second : text.startIndex)...]
        let kind = Kind(body[body.startIndex])
        let end = body.firstIndex { Kind($0) != kind } ?? body.endIndex
        guard kind == .blank, end < text.endIndex, end > second else { return end }
        return text.index(before: end)
    }

    func encodePiece(_ piece: Substring, into ids: inout [Int32]) {
        var symbols = piece.utf8.compactMap { byteIDs[Int($0)] }
        while symbols.count >= 2 {
            var best: (index: Int, merged: Merged)?
            for index in 0..<(symbols.count - 1) {
                guard let merged = merges[Self.key(symbols[index], symbols[index + 1])],
                    merged.rank < best?.merged.rank ?? .max
                else { continue }
                best = (index, merged)
            }
            guard let best else { break }
            symbols[best.index] = best.merged.id
            symbols.remove(at: best.index + 1)
        }
        ids.append(contentsOf: symbols)
    }

    private static func inUTF8(_ byte: Int) -> Bool {
        !(0xC0...0xC1).contains(byte) && byte < 0xF5
    }

    private static func key(_ left: Int32, _ right: Int32) -> UInt64 {
        (UInt64(UInt32(bitPattern: left)) << 32) | UInt64(UInt32(bitPattern: right))
    }
}
