import AwaazWriting

// ADR 0017 D25
struct MeetingWords {
    private(set) var given = ScreenWords()
    private(set) var withWindow = ScreenWords()
    private var names: [String] = []
    private var window = ScreenWords()

    mutating func know(_ names: [String]) {
        self.names = names
        given = ScreenWords(known: names)
        withWindow = ScreenWords(known: names, adding: window)
    }

    mutating func read(_ window: ScreenWords) {
        self.window = window
        withWindow = ScreenWords(known: names, adding: window)
    }

    func screen(usingWindow: Bool) -> ScreenWords {
        usingWindow ? withWindow : given
    }
}
