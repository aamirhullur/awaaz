// ADR 0002 D196
struct ResumeBudget {
    static let resumes = 6

    private let step: Int64
    private let firstDelay: Duration
    private var mark: Int64
    private var used = 0

    init(byteCount: Int64, having bytes: Int64, firstDelay: Duration) {
        step = max(1, byteCount / 1000)
        mark = bytes
        self.firstDelay = firstDelay
    }

    mutating func delay(having bytes: Int64) -> Duration? {
        if bytes - mark >= step {
            mark = bytes
            used = 0
        }
        guard used < Self.resumes else { return nil }
        defer { used += 1 }
        return firstDelay * min(1 << used, 4)
    }
}
