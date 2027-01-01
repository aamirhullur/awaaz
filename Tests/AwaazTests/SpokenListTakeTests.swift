import AwaazCore
import AwaazHotkey
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazInsert

// ADR 0005 D258
@MainActor
@Suite struct LineBreaksTests {
    nonisolated static let editor = "com.microsoft.VSCode"

    @Test(
        "a field of many lines keeps a list",
        arguments: [
            ("AXTextArea", [], "com.example.ternpad"),
            ("AXTextArea", ["composer"], "com.example.ternpad"),
            ("AXWebArea", ["page"], "com.example.ternpad"),
            ("AXTextArea", ["monaco-editor"], editor),
        ] as [(String, [String], String)])
    func keeps(role: String, classNames: [String], app: String) {
        #expect(LineBreaks.stay(in: role, classNames: classNames, app: app))
    }

    @Test(
        "one line, a terminal or a field nobody can tell does not",
        arguments: [
            ("AXTextField", [], "com.example.ternpad"),
            ("AXComboBox", [], "com.example.ternpad"),
            (nil, [], "com.example.ternpad"),
            ("AXTextArea", nil, "com.example.ternpad"),
            ("AXTextArea", [], nil),
            ("AXTextArea", [], ""),
            ("AXTextArea", [], "com.apple.Terminal"),
            ("AXTextArea", ["xterm-helper-textarea"], editor),
            ("AXTextArea", ["composer", "xterm"], "com.example.ternpad"),
            ("AXTextArea", [], editor),
            ("AXTextArea", [], "com.jetbrains.pycharm"),
        ] as [(String?, [String]?, String?)])
    func drops(role: String?, classNames: [String]?, app: String?) {
        #expect(!LineBreaks.stay(in: role, classNames: classNames, app: app))
    }
}

// ADR 0008 D154
extension LandingTakeTests {
    static let saidList = "Two things. One, call the bank. Two, book the flights."
    static let list = "Two things:\n1. Call the bank.\n2. Book the flights."
    static let terminal = FrontApp(pid: 42, bundleID: "com.apple.Terminal", name: "Terminal")

    @Test func aSpokenListLandsAndIsStoredOnLinesOfItsOwn() async throws {
        try await withRig(takes: [Self.saidList]) { rig in
            rig.focus.now = FakeFocus.field
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.pastes.texts.first == Self.list + " ")
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.finalText == Self.list)
            #expect(stored.rawText == Self.saidList)
            #expect(stored.receipt?.text == Self.list + " ")
        }
    }

    @Test(
        arguments: [
            ("com.apple.Terminal", "AXTextArea", []),
            ("com.example.ternpad", "AXTextField", []),
            ("com.example.ternpad", "AXTextArea", ["xterm"]),
            ("com.example.ternpad", "AXTextArea", nil),
        ] as [(String, String, [String]?)])
    func aSpokenListStaysOnOneLineWhereLinesMayNotKeep(
        bundleID: String, role: String, classNames: [String]?
    ) async throws {
        let front = FrontApp(pid: 42, bundleID: bundleID, name: "Tern Pad")
        try await withRig(takes: [Self.saidList], front: front) { rig in
            rig.focus.now = FocusSnapshot(
                pid: 42, role: role, isEditable: true, isSecure: false, caret: 0)
            rig.focus.classes = classNames
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.pastes.texts.first == Self.saidList + " ")
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.finalText == Self.saidList)
        }
    }

    @Test func aTerminalBroughtForwardBeforeTheReleaseGetsOneLine() async throws {
        try await withRig(takes: [Self.saidList]) { rig in
            rig.focus.now = FakeFocus.field
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.front.app = Self.terminal
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.pastes.texts.first == Self.saidList + " ")
        }
    }
}

// ADR 0008 D155
extension MissedTakeTests {
    nonisolated static let list = "1. Call the bank.\n2. Book the flights."

    @Test(arguments: [
        ("com.apple.Notes", list, list + " "),
        ("com.apple.Terminal", list, "1. Call the bank. 2. Book the flights. "),
        ("com.apple.Terminal", "First line\nsecond line", "First line\nsecond line "),
    ])
    func aListPastedAgainKeepsItsLinesOnlyWhereTheyFit(
        bundleID: String, text: String, expected: String
    ) async throws {
        let front = FrontApp(pid: 42, bundleID: bundleID, name: "Tern Pad")
        try await withRig(front: front) { rig in
            let take = Self.record(finalText: text)
            try rig.store.save(take, audioData: nil)
            #expect(await rig.coordinator.pasteAgain(take: take.id) == .pasted)
            #expect(rig.pastes.texts.first == expected)
        }
    }

    @Test func aListPastedAgainAfterAWordStartsOnALineOfItsOwn() async throws {
        let front = FrontApp(pid: 42, bundleID: "com.apple.Notes", name: "Notes")
        let focus = FakeFocus(around: CaretSurroundings(before: "g"))
        try await withRig(focus: focus, front: front) { rig in
            let take = Self.record(finalText: Self.list)
            try rig.store.save(take, audioData: nil)
            #expect(await rig.coordinator.pasteAgain(take: take.id) == .pasted)
            #expect(rig.pastes.texts.first == "\n" + Self.list + " ")
        }
    }
}
