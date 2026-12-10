import AppKit
import Testing

@testable import Awaaz

// ADR 0011 D384
@MainActor @Suite struct LinesScrollerTests {
    final class Rows: NSView {
        override var isFlipped: Bool { true }
    }

    static func lines() -> (NSWindow, NSScrollView, LinesScroller) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 133), styleMask: .borderless,
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 133))
        scroll.documentView = Rows(frame: NSRect(x: 0, y: 0, width: 300, height: 1000))
        let scroller = LinesScroller()
        scroll.hasVerticalScroller = true
        scroll.verticalScroller = scroller
        window.contentView = scroll
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        return (window, scroll, scroller)
    }

    @Test func aScrollerCallThatMovesNothingMarksNothing() {
        let (window, scroll, scroller) = Self.lines()
        defer { window.close() }
        var marks = 0
        scroller.moved = { marks += 1 }
        let start = scroll.contentView.bounds.origin
        _ = scroller.accessibilityPerformDecrement()
        scroller.setAccessibilityValue(scroller.doubleValue as NSNumber)
        #expect(scroll.contentView.bounds.origin == start, "at the top, nothing can move up")
        #expect(marks == 0, "only a call that moves the list is the person's")
    }

    @Test func aScrollerSetThatMovesTheListMarksItOnce() {
        let (window, scroll, scroller) = Self.lines()
        defer { window.close() }
        var marks = 0
        scroller.moved = { marks += 1 }
        let start = scroll.contentView.bounds.origin
        scroller.setAccessibilityValue(0.5 as NSNumber)
        #expect(scroll.contentView.bounds.origin != start, "the set moves the list")
        #expect(marks == 1, "one set is one mark, though AppKit sends the scroller's action in it")
    }
}
