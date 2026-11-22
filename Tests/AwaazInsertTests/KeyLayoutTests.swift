import CoreGraphics
import Foundation
import Testing

@testable import AwaazInsert

// ADR 0013 D201
@MainActor @Suite struct KeyLayoutTests {
    func pasteKey(_ id: String) throws -> CGKeyCode {
        let layout = try #require(KeyLayout.named("com.apple.keylayout." + id))
        return SystemKeyEvents.keyCode(for: .commandV, in: layout)
    }

    @Test func usAndAzertyPasteOnTheAnsiV() throws {
        #expect(try pasteKey("US") == 9)
        #expect(try pasteKey("ABC") == 9)
        #expect(try pasteKey("French") == 9)
        #expect(try pasteKey("French-PC") == 9)
        #expect(try pasteKey("Belgian") == 9)
        #expect(try pasteKey("German") == 9)
        #expect(try pasteKey("Colemak") == 9)
    }

    @Test func dvorakPastesOnTheKeyThatTypesV() throws {
        #expect(try pasteKey("Dvorak") == 47)
        let dvorak = try #require(KeyLayout.named("com.apple.keylayout.Dvorak"))
        #expect(dvorak.character(at: 9, modifiers: 0) == "k")
    }

    // ADR 0005 D179
    @Test func dvorakQwertyCommandKeepsTheQwertyShortcut() throws {
        let layout = try #require(KeyLayout.named("com.apple.keylayout.DVORAK-QWERTYCMD"))
        #expect(layout.character(at: 47, modifiers: 0) == "v")
        #expect(try pasteKey("DVORAK-QWERTYCMD") == 9)
    }

    // ADR 0005 D180
    @Test func nonLatinLayoutsFindVWithCommand() throws {
        for id in ["Russian", "Greek", "Hebrew"] {
            let layout = try #require(KeyLayout.named("com.apple.keylayout." + id))
            #expect(layout.character(at: 9, modifiers: 0) != "v")
            #expect(try pasteKey(id) == 9)
        }
    }

    @Test func noLayoutOrNoLetterKeepsTheStrokesKeyCode() throws {
        #expect(SystemKeyEvents.keyCode(for: .commandV, in: nil) == 9)
        let dvorak = try #require(KeyLayout.named("com.apple.keylayout.Dvorak"))
        #expect(SystemKeyEvents.keyCode(for: .delete, in: dvorak) == 51)
        let unknown = KeyStroke(keyCode: 9, flags: .maskCommand, character: "\u{263A}")
        #expect(SystemKeyEvents.keyCode(for: unknown, in: dvorak) == 9)
        #expect(SystemKeyEvents.keyCode(for: .commandV, in: KeyLayout(data: Data())) == 9)
    }

    @Test func anInputMethodHasNoKeyDataOfItsOwn() {
        #expect(KeyLayout.named("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese") == nil)
        #expect(KeyLayout.named("com.example.no.such.layout") == nil)
    }

    @Test func theCurrentLayoutTypesV() throws {
        let layout = try #require(KeyLayout.current())
        #expect(layout.keyCode(typing: "v") != nil)
    }
}
