import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct BoxStoreTests {
    static let composer = BoxPrint(role: "AXTextArea", placeholder: "Write a message")

    @Test func savesReadsAndForgetsBoxes() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            #expect(try store.boxMemory() == BoxMemory())

            var memory = BoxMemory()
            let at = Date(timeIntervalSince1970: 1_000)
            memory.record(Self.composer, app: "com.example.ternpad", name: "Tern Pad", at: at)
            memory.record(Self.composer, app: "arc#slack.com", name: "slack.com", at: at)
            try store.saveBoxes("com.example.ternpad", from: memory)
            try store.saveBoxes("arc#slack.com", from: memory)
            #expect(try store.boxMemory() == memory)

            memory.forget("arc#slack.com")
            try store.saveBoxes("arc#slack.com", from: memory)
            try store.forgetBoxes("never there")
            #expect(try store.boxMemory() == memory)
        }
    }

    // ADR 0007 D116
    @Test func boxesFromPreferencesComeInOnce() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var legacy = BoxMemory()
            legacy.record(
                Self.composer, app: "com.example.quill", name: "Quill",
                at: Date(timeIntervalSince1970: 1_000))
            try store.importLegacyBoxes(legacy)
            #expect(try store.boxMemory() == legacy)

            try store.forgetBoxes("com.example.quill")
            try store.importLegacyBoxes(legacy)
            #expect(try store.boxMemory() == BoxMemory())
        }
    }

    // ADR 0007 D116
    @Test func aStoreThatFoundNoBoxesInPreferencesTakesNoneLater() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.importLegacyBoxes(nil)
            var legacy = BoxMemory()
            legacy.record(
                Self.composer, app: "com.example.quill", name: "Quill",
                at: Date(timeIntervalSince1970: 1_000))
            try store.importLegacyBoxes(legacy)
            #expect(try store.boxMemory() == BoxMemory())
        }
    }
}
