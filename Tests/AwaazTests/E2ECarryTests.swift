import AppKit
import AwaazContext
import AwaazCore
import AwaazInsert
import Foundation
import Testing

@testable import Awaaz

// ADR 0013 D226
@MainActor
@Suite(.serialized) struct E2ECarryTests {
    private static func root() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-e2e-carry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aCarryRunCopiesAndPastesOffThePersonsClipboard() throws {
        let root = try Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        var parts = TakeCoordinator.Parts()
        parts.e2e(root: root, heard: "words", carries: true)
        #expect(parts.focus is AccessibilityFocusReader)
        #expect(parts.landing is ClickOnlyLanding)
        let before = NSPasteboard.general.changeCount
        let paster = parts.paster(OwnWriteRelay())
        try paster.copy("a carried take")
        try paster.copyAsText("a copied take")
        #expect(NSPasteboard.general.changeCount == before)
    }

    @Test func aPlainE2ERunKeepsItsPretendField() throws {
        let root = try Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        var parts = TakeCoordinator.Parts()
        parts.e2e(root: root, heard: "words", carries: false)
        #expect(parts.focus is E2EOutside)
        #expect(parts.accessibility is E2EOutside)
        #expect(!(parts.landing is ClickOnlyLanding))
    }

    // ADR 0013 D416
    @Test func aReadsFocusRunReadsTheAppInFrontThroughAccessibility() throws {
        let root = try Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        var parts = TakeCoordinator.Parts()
        parts.e2e(root: root, heard: "words", carries: false, readsFocus: true)
        #expect(parts.focus is AccessibilityFocusReader)
        #expect(parts.accessibility is SystemAccessibility)
        #expect(parts.pasteboard is E2EOutside)
        #expect(!(parts.landing is ClickOnlyLanding))
    }

    @Test func clickOnlyLandingFindsAndFocusesNothing() {
        let landing = ClickOnlyLanding()
        let field = LandingField(pid: 1, print: BoxPrint(role: "AXTextArea", placeholder: nil))
        #expect(landing.field(at: .zero, in: 1) == nil)
        #expect(landing.field(matching: [field.print], in: 1) == nil)
        #expect(!landing.focus(field))
    }

    // ADR 0013 D227
    @Test func copyWritesAPlainCopyToItsClipboard() throws {
        let clipboard = PrivateClipboard()
        Clipboard.copy("hello", to: clipboard)
        let item = try #require(clipboard.contents().items.first)
        #expect(item[PasteboardContents.stringType] == Data("hello".utf8))
        #expect(item.count == 1, "no transient or concealed marker, so managers keep it")
        #expect(Clipboard.shared is GeneralPasteboardWriter)
    }
}
