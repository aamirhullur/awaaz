import Foundation

// ADR 0007 D123
/// A JSON array written to a file one element at a time, so only the element being written is in memory; the bytes are the ones `encoder`, which must pretty print, gives for the whole array.
struct JSONArrayFile<Element: Encodable> {
    private let file: FileHandle
    private let encoder: JSONEncoder
    private var isEmpty = true

    init(writingTo file: FileHandle, encoder: JSONEncoder) {
        self.file = file
        self.encoder = encoder
    }

    init(creating url: URL, encoder: JSONEncoder) throws {
        try Data().write(to: url, options: .withoutOverwriting)
        self.init(writingTo: try FileHandle(forWritingTo: url), encoder: encoder)
    }

    mutating func append(_ element: Element) throws {
        let alone = try encoder.encode([element])
        var piece = Data((isEmpty ? "[\n" : ",\n").utf8)
        piece.append(alone.dropFirst(2).dropLast(2))
        try file.write(contentsOf: piece)
        isEmpty = false
    }

    func finish() throws {
        try file.write(contentsOf: isEmpty ? encoder.encode([Element]()) : Data("\n]".utf8))
        try file.close()
    }
}
