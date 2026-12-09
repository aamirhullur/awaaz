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

    final class Paged: NSView {
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            guard event.keyCode == Self.pageUp, let clip = enclosingScrollView?.contentView
            else { return }
            clip.scroll(to: NSPoint(x: 0, y: max(0, clip.bounds.origin.y - 100)))
        }

        static let pageUp: UInt16 = 116
        static let downArrow: UInt16 = 125
    }

    static func keyed() -> (MeetingWindow, NSScrollView, OverlayScroller.Pin) {
        let window = MeetingWindow(reach: .keys)
        window.setFrame(NSRect(x: 0, y: 0, width: 300, height: 133), display: false)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 133))
        let rows = Paged(frame: NSRect(x: 0, y: 0, width: 300, height: 1000))
        scroll.documentView = rows
        window.contentView = scroll
        let pin = OverlayScroller.Pin(frame: .zero)
        rows.addSubview(pin)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 867))
        window.makeFirstResponder(rows)
        return (window, scroll, pin)
    }

    static func press(_ code: UInt16, in window: NSWindow) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: " ",
            charactersIgnoringModifiers: " ", isARepeat: false, keyCode: code)
        if let event { window.sendEvent(event) }
    }

    @Test func aKeyThatScrollsTheListMarksItOnce() {
        let (window, scroll, pin) = Self.keyed()
        defer { window.close() }
        var marks: [OverlayScroller.Mark.Kind] = []
        pin.marked = { marks.append($0.kind) }
        Self.press(Paged.pageUp, in: window)
        #expect(scroll.contentView.bounds.origin.y == 767, "Page Up moves the list")
        #expect(marks == [.key], "the key that moved the list is the person's, marked once")
    }

    @Test func aKeyThatMovesNothingMarksNothing() {
        let (window, scroll, pin) = Self.keyed()
        defer { window.close() }
        var marks: [OverlayScroller.Mark.Kind] = []
        pin.marked = { marks.append($0.kind) }
        Self.press(Paged.downArrow, in: window)
        #expect(scroll.contentView.bounds.origin.y == 867)
        #expect(marks.isEmpty, "a key that leaves the list alone is not a scroll")
    }
}
