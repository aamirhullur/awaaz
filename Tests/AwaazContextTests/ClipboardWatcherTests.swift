import Testing

@testable import AwaazContext

@Suite struct ClipboardWatcherTests {
    @Test func markReturnsTheCurrentChangeCount() {
        let watcher = ClipboardWatcher(pasteboard: FakePasteboardReader(changeCount: 7, text: "a"))
        #expect(watcher.mark() == 8)
    }

    @Test func unchangedCountYieldsNothing() {
        let watcher = ClipboardWatcher(pasteboard: FakePasteboardReader(changeCount: 7, text: "a"))
        #expect(watcher.changed(since: 7) == nil)
    }

    @Test func movedCountYieldsTheText() {
        let watcher = ClipboardWatcher(pasteboard: FakePasteboardReader(changeCount: 8, text: "a"))
        #expect(watcher.changed(since: 7) == "b")
    }

    @Test func movedCountWithoutTextYieldsNothing() {
        let watcher = ClipboardWatcher(pasteboard: FakePasteboardReader(changeCount: 8, text: nil))
        #expect(watcher.changed(since: 7) == nil)
    }

    @Test func productionInitialiserBuilds() {
        _ = ClipboardWatcher()
    }
}
