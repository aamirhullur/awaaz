import CoreGraphics
import Foundation
import Testing

@testable import AwaazCore

@Suite struct ValueTests {
    @Test(
        "failures describe themselves in one sentence",
        arguments: [
            (TakeFailure.captureFailed("no device"), "Microphone capture failed: no device"),
            (.recognitionFailed("assets missing"), "Speech recognition failed: assets missing"),
            (.noEditableTarget, "No text field is focused"),
            (.storeFailed("disk full"), "Saving the take failed: disk full"),
            (.enginePreparing, "The English model is still being prepared"),
            (.stuck, "The take did not finish"),
        ])
    func failureDescriptions(failure: TakeFailure, expected: String) {
        #expect(failure.description == expected)
    }

    @Test("a receipt stored before the pid was recorded still decodes")
    func receiptWithoutPIDDecodes() throws {
        let json = Data(
            #"{"text":"Hello","insertedAt":5,"bundleID":"com.apple.Notes","anchorCaret":5}"#.utf8)
        let receipt = try JSONDecoder().decode(Receipt.self, from: json)
        #expect(receipt.text == "Hello")
        #expect(receipt.pid == nil)
    }

    @Test(
        "take modes round trip through JSON",
        arguments: [
            TakeMode.dictate, .raw, .rewrite(selection: "make it shorter"),
        ])
    func modeRoundTrip(mode: TakeMode) throws {
        let data = try JSONEncoder().encode(mode)
        #expect(try JSONDecoder().decode(TakeMode.self, from: data) == mode)
    }

    @Test("the insertion point is the caret when its bounds are believable")
    func insertionPointFollowsTheCaret() {
        let focus = FocusSnapshot(
            pid: 1, role: "AXTextArea", isEditable: true, isSecure: false,
            frame: CGRect(x: 100, y: 200, width: 400, height: 300),
            caretFrame: CGRect(x: 180, y: 420, width: 2, height: 20))
        #expect(focus.insertionPoint == CGPoint(x: 181, y: 430))
    }

    @Test("caret bounds far outside the frame fall back to the frame")
    func strayCaretFallsBackToTheFrame() {
        let focus = FocusSnapshot(
            pid: 1, role: "AXTextField", isEditable: true, isSecure: false,
            frame: CGRect(x: 100, y: 200, width: 400, height: 30),
            caretFrame: CGRect(x: 0, y: 0, width: 0, height: 0))
        #expect(focus.insertionPoint == CGPoint(x: 200, y: 215))
    }

    @Test("no frame and no caret bounds means no insertion point")
    func nothingReported() {
        let focus = FocusSnapshot(pid: 1, role: "AXTextField", isEditable: true, isSecure: false)
        #expect(focus.insertionPoint == nil)
        var framed = focus
        framed.frame = CGRect(x: 0, y: 0, width: 80, height: 20)
        #expect(framed.insertionPoint == CGPoint(x: 20, y: 10))
    }
}
