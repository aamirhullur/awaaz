import AwaazCore
import Foundation
import Testing

@testable import AwaazContext

@Suite struct ContextCaptureTests {
    let focus = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 3)
    let app = FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42)

    func capture(
        reader: FakeAccessibility, pasteboard: FakePasteboardReader, focus: FocusSnapshot? = nil
    ) -> ContextCapture {
        ContextCapture(
            focus: { _ in focus }, reader: reader,
            clipboard: ClipboardWatcher(pasteboard: pasteboard))
    }

    @Test func assemblesEveryFieldFromTheReads() {
        let reader = FakeAccessibility(
            app: app, titles: [42: "Ideas", 43: "Other window"],
            texts: [42: FocusedText(selection: "some words", value: "all the words")])
        let pasteboard = FakePasteboardReader(changeCount: 9, text: "copied")
        let before = Date.now
        let context = capture(reader: reader, pasteboard: pasteboard, focus: focus)
            .snapshot(clipboardSince: 8)
        #expect(context.appBundleID == "com.apple.Notes")
        #expect(context.appName == "Notes")
        #expect(context.windowTitle == "Ideas")
        #expect(context.focus == focus)
        #expect(context.selection == "some words")
        #expect(context.fieldText == "all the words")
        #expect(context.clipboard == "copied")
        #expect(context.startedAt >= before)
        #expect(context.startedAt <= Date.now)
    }

    @Test func secureFocusYieldsNoSelectionFieldTextOrClipboard() {
        let secure = FocusSnapshot(
            pid: 42, role: "AXTextField", isEditable: true, isSecure: true, caret: 8)
        let reader = FakeAccessibility(
            app: app, titles: [42: "Sign in"],
            texts: [42: FocusedText(selection: "hunter2", value: "hunter2hunter2")])
        let pasteboard = FakePasteboardReader(changeCount: 9, text: "hunter2")
        let context = capture(reader: reader, pasteboard: pasteboard, focus: secure)
            .snapshot(clipboardSince: 8)
        #expect(context.selection == nil)
        #expect(context.fieldText == nil)
        #expect(context.clipboard == nil)
        #expect(context.focus == secure)
        #expect(context.appBundleID == "com.apple.Notes")
        #expect(context.windowTitle == "Sign in")
    }

    @Test func clipboardIsNilWhenTheCountDidNotMove() {
        let reader = FakeAccessibility(app: app)
        let pasteboard = FakePasteboardReader(changeCount: 9, text: "copied")
        let context = capture(reader: reader, pasteboard: pasteboard).snapshot(clipboardSince: 9)
        #expect(context.clipboard == nil)
    }

    @Test func clipboardIsNilWithoutAMark() {
        let reader = FakeAccessibility(app: app)
        let pasteboard = FakePasteboardReader(changeCount: 9, text: "copied")
        let context = capture(reader: reader, pasteboard: pasteboard).snapshot(clipboardSince: nil)
        #expect(context.clipboard == nil)
    }

    @Test func oversizedFieldTextIsDropped() {
        let long = String(repeating: "x", count: ContextCapture.fieldTextLimit)
        let reader = FakeAccessibility(app: app, texts: [42: FocusedText(value: long)])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard, focus: focus)
            .snapshot(clipboardSince: 1)
        #expect(context.fieldText == nil)
    }

    @Test func fieldTextJustUnderTheLimitIsKept() {
        let text = String(repeating: "x", count: ContextCapture.fieldTextLimit - 1)
        let reader = FakeAccessibility(app: app, texts: [42: FocusedText(value: text)])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard, focus: focus)
            .snapshot(clipboardSince: 1)
        #expect(context.fieldText == text)
    }

    @Test func emptySelectionBecomesNil() {
        let reader = FakeAccessibility(
            app: app, texts: [42: FocusedText(selection: "", value: "v")])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard, focus: focus)
            .snapshot(clipboardSince: 1)
        #expect(context.selection == nil)
        #expect(context.fieldText == "v")
    }

    @Test func noFrontmostAppLeavesAppFieldsEmpty() {
        let reader = FakeAccessibility(app: nil, titles: [42: "Ideas"])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard, focus: focus)
            .snapshot(clipboardSince: 1)
        #expect(context.appBundleID == nil)
        #expect(context.appName == nil)
        #expect(context.windowTitle == nil)
        #expect(context.focus == focus)
    }

    @Test func windowTitleComesFromTheFrontmostProcess() {
        let reader = FakeAccessibility(app: app, titles: [43: "Wrong window"])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard).snapshot(clipboardSince: 1)
        #expect(context.windowTitle == nil)
    }

    // ADR 0006 D46
    @Test func theFocusIsAskedForWithTheAppInFront() {
        let reader = FakeAccessibility(app: app)
        let capture = ContextCapture(
            focus: { [focus] front in front == 42 ? focus : nil }, reader: reader,
            clipboard: ClipboardWatcher(
                pasteboard: FakePasteboardReader(changeCount: 1, text: nil)))
        #expect(capture.snapshot(clipboardSince: nil).focus == focus)
    }

    // ADR 0006 D46
    @Test func theTextIsReadFromTheAppTheFocusIsIn() {
        let launcher = FocusSnapshot(
            pid: 43, role: "AXTextField", isEditable: true, isSecure: false, caret: 0)
        let reader = FakeAccessibility(
            app: app,
            texts: [
                42: FocusedText(selection: "behind", value: "behind"),
                43: FocusedText(selection: "typed here", value: "typed here"),
            ])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard, focus: launcher)
            .snapshot(clipboardSince: nil)
        #expect(context.selection == "typed here")
        #expect(context.fieldText == "typed here")
        #expect(context.appBundleID == "com.apple.Notes")
    }

    // ADR 0006 D46
    @Test func noFocusedElementReadsNoText() {
        let reader = FakeAccessibility(
            app: app, texts: [42: FocusedText(selection: "words", value: "words")])
        let pasteboard = FakePasteboardReader(changeCount: 1, text: nil)
        let context = capture(reader: reader, pasteboard: pasteboard)
            .snapshot(clipboardSince: nil)
        #expect(context.selection == nil)
        #expect(context.fieldText == nil)
    }

    @Test func productionInitialiserBuildsWithoutReading() {
        _ = ContextCapture(focus: { _ in nil })
    }
}
