import AwaazWriting

// ADR 0020 D9
enum PromptPiece: Equatable {
    static let opening = "<|turn>"
    static let closing = "<turn|>"

    case control(String)
    case text(String)
}

extension WriterPrompt {
    var pieces: [PromptPiece] {
        var pieces: [PromptPiece] = []
        for (role, text) in [("system", system), ("user", user)] {
            pieces += [
                .control(PromptPiece.opening), .text("\(role)\n\(text)"),
                .control(PromptPiece.closing), .text("\n"),
            ]
        }
        return pieces + [.control(PromptPiece.opening), .text("model\n")]
    }
}
