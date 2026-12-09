import AppKit
import AwaazMeetings
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D384
@MainActor @Suite struct LinesMotionTests {
    @Observable final class Call {
        var excerpt = MeetingExcerpt()
        var presses = 0

        init(lines count: Int) {
            excerpt.add(LinesMotionTests.lines(from: 0, count: count))
        }
    }

    struct Panel: View {
        let call: Call

        var body: some View {
            MeetingPanelLines(excerpt: call.excerpt, isPaused: false)
                .frame(width: Brand.Meeting.width)
                .environment(\.latestPresses, call.presses)
                .environment(\._accessibilityReduceMotion, false)
        }
    }

    static let said = [
        "Offline mode ships for every plan on Monday.",
        "Then the email leads with it, and the pricing page says it twice.",
        "Good.",
        "Shortcuts get one line at the end, after the screenshots.",
    ]

    static func lines(from start: Int, count: Int) -> [HeardLine] {
        (start..<start + count).map { index in
            HeardLine(
                track: index.isMultiple(of: 2) ? .call : .you, start: Double(index) * 3,
                end: Double(index) * 3 + 2, words: [],
                text: "\(index + 1). \(said[index % said.count])", level: 0.3)
        }
    }

    struct Lines {
        let view: NSScrollView

        var offset: CGFloat { view.contentView.bounds.origin.y }
        var document: CGFloat { view.documentView?.frame.height ?? 0 }
        var bottom: CGFloat { max(0, document - view.contentView.bounds.height) }
        var isAtBottom: Bool { offset >= bottom - 1 }

        static func find(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(find(in:)).first
        }
    }

    static func hosting(_ call: Call, _ body: (NSView, Lines) throws -> Void) throws {
        let host = NSHostingView(rootView: Panel(call: call))
        let frame = NSRect(x: 0, y: 0, width: Brand.Meeting.width, height: 240)
        let window = NSWindow(
            contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        host.frame = frame
        defer {
            window.contentView = nil
            window.close()
        }
        pump(host) { Lines.find(in: host)?.verticalScroller is LinesScroller }
        let view = try #require(Lines.find(in: host))
        try #require(view.verticalScroller is LinesScroller, "the panel's own scroller is in")
        let lines = Lines(view: view)
        let opened = pump(host) { lines.bottom > 0 && lines.isAtBottom }
        try #require(opened, "the call opens at its end")
        settle(host, lines)
        try body(host, lines)
    }

    @discardableResult
    static func pump(_ host: NSView, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(10)
        while Date() < end {
            host.layoutSubtreeIfNeeded()
            if done() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        return done()
    }

    static func settle(_ host: NSView, _ lines: Lines) {
        var last = (lines.offset, lines.document)
        var still = Date()
        let end = Date().addingTimeInterval(5)
        while Date() < end, Date().timeIntervalSince(still) < 0.6 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
            let now = (lines.offset, lines.document)
            if now != last {
                last = now
                still = Date()
            }
        }
    }

    @Test func aScrollerSetRightAfterACatchUpIsAskedStaysWhereItLeftTheLines() throws {
        let call = Call(lines: 8)
        try Self.hosting(call) { host, lines in
            let grown = lines.document
            call.excerpt.add(Self.lines(from: 8, count: 1))
            try #require(Self.pump(host) { lines.document > grown }, "the new line lays out")
            let scroller = try #require(lines.view.verticalScroller)
            scroller.setAccessibilityValue(0.5 as NSNumber)
            let left = lines.offset
            let away = lines.bottom - left
            #expect(away > LinesFollow.slack, "the set leaves the lines \(away) pt from the end")
            Self.settle(host, lines)
            #expect(
                lines.bottom - lines.offset > away / 2,
                "the lines stay near \(left) where the set left them, not \(lines.offset)"
                    + " of \(lines.bottom)")
        }
    }

    @Test func aScrollerSetRightAfterLatestIsPressedStaysWhereItLeftTheLines() throws {
        let call = Call(lines: 40)
        try Self.hosting(call) { host, lines in
            let scroller = try #require(lines.view.verticalScroller)
            scroller.setAccessibilityValue(0 as NSNumber)
            Self.settle(host, lines)
            let top = lines.offset
            try #require(lines.bottom - top > 200, "the set took the lines up from their end")
            call.presses += 1
            try #require(Self.pump(host) { lines.offset > top }, "Latest's jump sets out")
            scroller.setAccessibilityValue(0.3 as NSNumber)
            let left = lines.offset
            let away = lines.bottom - left
            #expect(away > LinesFollow.slack, "the set leaves the lines \(away) pt from the end")
            Self.settle(host, lines)
            #expect(
                lines.bottom - lines.offset > away / 2,
                "the lines stay near \(left) where the set left them, not \(lines.offset)"
                    + " of \(lines.bottom)")
        }
    }
}
