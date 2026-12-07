import Testing

@testable import AwaazInsert

@Suite struct CaretSurroundingsTests {
    @Test("the characters on each side of the caret")
    func middle() {
        let field = FakeField(text: "Hello world", caret: 5)
        #expect(CaretSurroundings.read(from: field) == CaretSurroundings(before: "o", after: " "))
    }

    @Test("nothing before the start of the field and nothing after its end")
    func edges() {
        #expect(
            CaretSurroundings.read(from: FakeField(text: "Hello", caret: 0))
                == CaretSurroundings(after: "H"))
        #expect(
            CaretSurroundings.read(from: FakeField(text: "Hello"))
                == CaretSurroundings(before: "o"))
        let empty = FakeField(text: "")
        #expect(CaretSurroundings.read(from: empty) == CaretSurroundings())
        #expect(empty.rangedReads == 0)
    }

    @Test("a character outside the basic plane is read whole")
    func surrogatePairs() {
        let face: Character = "\u{1F600}"
        let field = FakeField(text: "a\(face)b\(face)c", caret: 4)
        #expect(CaretSurroundings.read(from: field) == CaretSurroundings(before: "b", after: face))
        field.update { $0.caret = 3 }
        #expect(CaretSurroundings.read(from: field) == CaretSurroundings(before: face, after: "b"))
    }

    @Test("nil when the field reports no caret, one past its text, or cannot be read")
    func unreadable() {
        let field = FakeField(text: "Hello")
        field.update { $0.caret = nil }
        #expect(CaretSurroundings.read(from: field) == nil)
        field.update { $0.caret = 9 }
        #expect(CaretSurroundings.read(from: field) == nil)
        field.update {
            $0.caret = 2
            $0.isFailing = true
        }
        #expect(CaretSurroundings.read(from: field) == nil)
    }
}
