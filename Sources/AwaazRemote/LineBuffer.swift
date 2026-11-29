struct LineBuffer: Sendable {
    enum Line: Equatable, Sendable {
        case text([UInt8])
        case tooLong
    }

    let limit: Int
    private var pending: [UInt8] = []
    private var skipping = false

    init(limit: Int = 64 * 1024) {
        self.limit = limit
    }

    mutating func append(_ bytes: some Collection<UInt8>) -> [Line] {
        var lines: [Line] = []
        for byte in bytes {
            if byte == UInt8(ascii: "\n") {
                if !skipping { lines.append(.text(pending)) }
                pending.removeAll(keepingCapacity: true)
                skipping = false
            } else if !skipping {
                pending.append(byte)
                if pending.count > limit {
                    lines.append(.tooLong)
                    pending.removeAll()
                    skipping = true
                }
            }
        }
        return lines
    }
}
