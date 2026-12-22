// ADR 0020 D3
protocol WriterEngine: AnyObject {
    var contextSize: Int { get }

    func tokens(of prompt: [PromptPiece]) throws -> [Int32]
    func forget()
    func read(_ tokens: ArraySlice<Int32>) throws
    func next() -> Int32?
    func bytes(of token: Int32) -> [UInt8]
}

// ADR 0020 D6
private let readAtOnce = 512

extension WriterEngine {
    // ADR 0020 D6
    func answer(
        _ prompt: [PromptPiece], upTo limit: Int, onText: (String) -> Void
    ) throws -> ModelAnswer {
        let ids = try tokens(of: prompt)
        guard ids.count + limit <= contextSize else {
            throw WriterModelError.tooLong(tokens: ids.count)
        }
        forget()
        for start in stride(from: 0, to: ids.count, by: readAtOnce) {
            try Task.checkCancellation()
            try read(ids[start..<min(start + readAtOnce, ids.count)])
        }
        var text = ""
        var stream = TextStream()
        for _ in 0..<limit {
            try Task.checkCancellation()
            guard let token = next() else { return ModelAnswer(text: text, isWhole: true) }
            let said = stream.add(bytes(of: token))
            if !said.isEmpty {
                text += said
                onText(said)
            }
            try read([token])
        }
        return ModelAnswer(text: text, isWhole: next() == nil)
    }
}
