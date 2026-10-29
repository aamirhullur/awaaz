import Foundation
import Testing

@testable import AwaazCore

@Suite struct BoxPrintTests {
    private let composer = BoxPrint(
        role: "AXTextArea", placeholder: "Write a message. @ people, # topics, / actions",
        domClasses: ["tiptap", "ProseMirror", "composer-tiptap"])

    @Test func theSameBoxMatches() {
        #expect(composer.matches(composer))
    }

    @Test func thePlaceholderDecidesBeforeTheClasses() {
        var other = composer
        other.placeholder = "Search threads"
        #expect(!composer.matches(other))
    }

    @Test func aClassAddedWhileFocusedStillMatchesABoxWithNoName() {
        let editor = BoxPrint(
            role: "AXTextArea",
            domClasses: ["tiptap", "ProseMirror", "composer-tiptap", "block", "min-h-19"])
        var focused = editor
        focused.domClasses.append("ProseMirror-focused")
        #expect(editor.matches(focused))
    }

    @Test func boxesWithFewClassesInCommonDoNotMatch() {
        let one = BoxPrint(role: "AXTextArea", domClasses: ["search", "input"])
        let other = BoxPrint(role: "AXTextArea", domClasses: ["composer", "input"])
        #expect(!one.matches(other))
    }

    @Test func aPlaceholderThatNamesTheChannelStillMatches() {
        let accounts = BoxPrint(role: "AXTextArea", placeholder: "Message #accounts")
        let general = BoxPrint(role: "AXTextArea", placeholder: "Message #general")
        #expect(accounts.matches(general))
    }

    @Test func anotherBoxDoesNotMatch() {
        let search = BoxPrint(role: "AXTextArea", placeholder: "Search threads")
        let message = BoxPrint(role: "AXTextArea", placeholder: "Message #general")
        #expect(!search.matches(message))
    }

    @Test func anotherRoleDoesNotMatch() {
        var field = composer
        field.role = "AXTextField"
        #expect(!composer.matches(field))
    }

    @Test func aBoxWithNothingToSayIsNotDistinctive() {
        #expect(!BoxPrint(role: "AXTextArea", placeholder: "  ").isDistinctive)
        #expect(BoxPrint(role: "AXTextArea", domID: "prompt").isDistinctive)
    }
}

@Suite struct BoxMemoryTests {
    private let app = "com.example.ternpad"
    private let composer = BoxPrint(role: "AXTextArea", placeholder: "Ask anything")
    private let search = BoxPrint(role: "AXTextField", placeholder: "Search")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aBoxIsTrustedAfterThreePastes() {
        var memory = BoxMemory()
        memory.record(composer, app: app, name: "Tern Pad", at: now)
        memory.record(composer, app: app, name: "Tern Pad", at: now)
        #expect(memory.trusted(for: app).isEmpty)
        memory.record(composer, app: app, name: "Tern Pad", at: now)
        #expect(memory.trusted(for: app) == [composer])
        #expect(memory.trustedApps.map(\.name) == ["Tern Pad"])
    }

    @Test func theMostUsedBoxComesFirst() {
        var memory = BoxMemory()
        for _ in 0..<3 { memory.record(search, app: app, name: nil, at: now) }
        for _ in 0..<4 { memory.record(composer, app: app, name: nil, at: now) }
        #expect(memory.trusted(for: app) == [composer, search])
    }

    @Test func anAppKeepsThreeBoxes() {
        var memory = BoxMemory()
        for index in 0..<5 {
            memory.record(
                BoxPrint(role: "AXTextField", domID: "field\(index)"), app: app, name: nil,
                at: now)
        }
        #expect(memory.boxes[app]?.count == BoxMemory.perApp)
    }

    @Test func aBoxWithNothingToSayIsNotRecorded() {
        var memory = BoxMemory()
        memory.record(BoxPrint(role: "AXTextArea"), app: app, name: nil, at: now)
        #expect(memory.boxes[app] == nil)
    }

    @Test func forgetClearsTheApp() {
        var memory = BoxMemory()
        for _ in 0..<3 { memory.record(composer, app: app, name: "Tern Pad", at: now) }
        memory.forget(app)
        #expect(memory.trusted(for: app).isEmpty)
        #expect(memory.trustedApps.isEmpty)
    }

    @Test func anEarlierBuildsMemoryIsReadFromDefaults() throws {
        let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var memory = BoxMemory()
        for _ in 0..<3 { memory.record(composer, app: app, name: "Tern Pad", at: now) }
        #expect(BoxMemory.legacy(in: defaults) == nil)
        defaults.set(try JSONEncoder().encode(memory), forKey: BoxMemory.legacyDefaultsKey)
        #expect(BoxMemory.legacy(in: defaults) == memory)
    }
}
