// ADR 0020 D6
struct TextStream {
    private var held: [UInt8] = []

    mutating func add(_ bytes: [UInt8]) -> String {
        held += bytes
        let whole = held.count - unfinished
        defer { held.removeFirst(whole) }
        return String(decoding: held.prefix(whole), as: UTF8.self)
    }

    private var unfinished: Int {
        for (index, byte) in held.reversed().prefix(3).enumerated() where byte & 0xC0 != 0x80 {
            let length = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
            return length > index + 1 ? index + 1 : 0
        }
        return 0
    }
}
