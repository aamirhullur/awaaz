// ADR 0015 D23
struct NativeFrames<Input: AsyncIteratorProtocol<UInt8, any Error>> {
    enum Frame: Equatable {
        case message([UInt8])
        case oversized
    }

    static var limit: Int { 64 * 1024 }

    private var input: Input

    init(_ input: Input) {
        self.input = input
    }

    mutating func next() async throws -> Frame? {
        var length = 0
        for shift in stride(from: 0, to: 32, by: 8) {
            guard let byte = try await input.next(isolation: #isolation) else { return nil }
            length |= Int(byte) << shift
        }
        guard length <= Self.limit else {
            for _ in 0..<length {
                guard try await input.next(isolation: #isolation) != nil else { return nil }
            }
            return .oversized
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(length)
        for _ in 0..<length {
            guard let byte = try await input.next(isolation: #isolation) else { return nil }
            bytes.append(byte)
        }
        return .message(bytes)
    }
}
