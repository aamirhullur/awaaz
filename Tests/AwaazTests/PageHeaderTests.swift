import AppKit
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D398
@MainActor @Suite struct PageHeaderTests {
    static let width: CGFloat = 320
    static let across = width - Brand.Spacing.lg
    static let longTitle =
        "Today you said 1,234 words, most of them to Bramblewood Correspondence Studio"
    static let longSubtitle =
        "What this page holds, where it keeps it, and how to take it with you or get rid of it."

    static func height(_ view: some View, width: CGFloat) -> CGFloat {
        NSHostingView(rootView: view.frame(width: width)).fittingSize.height
    }

    static func title(_ text: String) -> some View {
        Text(text).font(Brand.PageHeader.title).tracking(Brand.PageHeader.titleTracking)
    }

    static func caption(_ text: String) -> some View {
        Text(text).font(Brand.PageHeader.subtitle)
    }

    @Test func aTitleThatWrapsMakesTheHeaderTallEnoughToHoldIt() {
        let line = Self.height(Self.title("Today"), width: Self.across)
        let wrapped = Self.height(Self.title(Self.longTitle), width: Self.across)
        #expect(wrapped > line * 2, "the title wraps at \(Self.across) pt")
        let header = Self.height(PageHeader(Self.longTitle), width: Self.width)
        #expect(
            header >= wrapped + Brand.PageHeader.bottom - 1,
            "the header is \(header) pt tall for a title \(wrapped) pt tall")
    }

    @Test func aSubtitleThatWrapsMakesTheHeaderTallEnoughToHoldIt() {
        let title = Self.height(Self.title("Privacy"), width: Self.across)
        let line = Self.height(Self.caption("Privacy"), width: Self.across)
        let wrapped = Self.height(Self.caption(Self.longSubtitle), width: Self.across)
        #expect(wrapped > line * 1.5, "the subtitle wraps at \(Self.across) pt")
        let header = Self.height(
            PageHeader("Privacy", subtitle: Text(Self.longSubtitle)), width: Self.width)
        #expect(
            header >= title + wrapped + Brand.PageHeader.bottom - 1,
            "the header is \(header) pt tall for a \(title) pt title over a \(wrapped) pt subtitle"
        )
    }
}
