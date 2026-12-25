import AppKit
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0013 D263
@MainActor
enum Offscreen {
    enum Appearance: String, CaseIterable, Sendable {
        case light
        case dark

        var appearance: NSAppearance? {
            NSAppearance(named: self == .light ? .aqua : .darkAqua)
        }

        var colorScheme: ColorScheme {
            self == .light ? .light : .dark
        }
    }

    enum Size: Sendable {
        case fixed(CGSize)
        case width(CGFloat)
    }

    // ADR 0013 D264
    static let locale = Locale(identifier: "en_US")

    // ADR 0013 D265
    private static let settleTurns = 6
    private static let turn: TimeInterval = 0.005

    static func host<V: View, Result>(
        _ view: V, size: Size, appearance: Appearance,
        _ body: (NSHostingView<AnyView>) throws -> Result
    ) rethrows -> Result {
        trackpadScrollers()
        let root = AnyView(
            view
                .environment(\.locale, locale)
                .environment(\.calendar, AppClock.calendar)
                .environment(\.timeZone, AppClock.calendar.timeZone)
                .environment(\.colorScheme, appearance.colorScheme)
                // ADR 0013 D266
                .background(Brand.Color.background))
        let host = NSHostingView(rootView: root)
        host.appearance = appearance.appearance
        let frame = CGRect(origin: .zero, size: initialSize(size))
        let window = ActiveWindow(
            contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = appearance.appearance
        window.animationBehavior = .none
        window.contentView = host
        host.frame = frame
        window.drawAsKey()
        settle(host, size: size, window: window)
        defer {
            window.contentView = nil
            window.close()
            assertNoVisibleWindow()
        }
        return try body(host)
    }

    static func hostAsync<V: View, Result>(
        _ view: V, size: Size, appearance: Appearance,
        _ body: (NSHostingView<AnyView>) async throws -> Result
    ) async throws -> Result {
        trackpadScrollers()
        let root = AnyView(
            view
                .environment(\.locale, locale)
                .environment(\.calendar, AppClock.calendar)
                .environment(\.timeZone, AppClock.calendar.timeZone)
                .environment(\.colorScheme, appearance.colorScheme)
                // ADR 0013 D266
                .background(Brand.Color.background))
        let host = NSHostingView(rootView: root)
        host.appearance = appearance.appearance
        let frame = CGRect(origin: .zero, size: initialSize(size))
        let window = ActiveWindow(
            contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = appearance.appearance
        window.animationBehavior = .none
        window.contentView = host
        host.frame = frame
        window.drawAsKey()
        settle(host, size: size, window: window)
        defer {
            window.contentView = nil
            window.close()
            assertNoVisibleWindow()
        }
        return try await body(host)
    }

    static func image<V: View>(_ view: V, size: Size, appearance: Appearance) -> NSImage {
        host(view, size: size, appearance: appearance) { host in
            draw(host)
        }
    }

    struct Frame {
        let elapsed: Duration
        let image: CGImage
    }

    // ADR 0013 D267
    static func frames<V: View>(
        of view: V, size: Size, appearance: Appearance, change: () -> Void,
        every interval: Duration = .milliseconds(20), for span: Duration = .milliseconds(300)
    ) -> [Frame] {
        frames(
            of: view, size: size, appearance: appearance, change: { _ in change() },
            every: interval, for: span)
    }

    static func frames<V: View>(
        of view: V, size: Size, appearance: Appearance, change: (NSView) -> Void,
        every interval: Duration = .milliseconds(20), for span: Duration = .milliseconds(300)
    ) -> [Frame] {
        host(view, size: size, appearance: appearance) { host in
            var frames = [frame(of: host, at: .zero)]
            let clock = ContinuousClock()
            let start = clock.now
            change(host)
            // ADR 0013 D428
            var elapsed = Duration.zero
            while elapsed < span {
                pump(interval / .seconds(1))
                host.layoutSubtreeIfNeeded()
                elapsed = clock.now - start
                frames.append(frame(of: host, at: elapsed))
            }
            return frames.compactMap(\.self)
        }
    }

    // ADR 0013 D443
    private static let heldTurns = 400
    private static let steadyDraws = 3

    // ADR 0013 D443
    static func settled<V: View, Mark: Equatable>(
        of view: V, size: Size, appearance: Appearance, change: () -> Void,
        mark: (CGImage) -> Mark, ready: (_ before: Mark, _ now: Mark) -> Bool
    ) -> (before: CGImage, after: CGImage)? {
        host(view, size: size, appearance: appearance) { host in
            guard let before = frame(of: host, at: .zero)?.image else { return nil }
            let first = mark(before)
            change()
            var last: Mark?
            var steady = 0
            for _ in 0..<heldTurns {
                pump(turn)
                host.layoutSubtreeIfNeeded()
                guard let now = frame(of: host, at: .zero)?.image else { continue }
                let marked = mark(now)
                steady = ready(first, marked) && marked == last ? steady + 1 : 0
                last = marked
                if steady >= steadyDraws { return (before, now) }
            }
            return nil
        }
    }

    private static func frame(of host: NSView, at elapsed: Duration) -> Frame? {
        draw(host).cgImage(forProposedRect: nil, context: nil, hints: nil).map {
            Frame(elapsed: elapsed, image: $0)
        }
    }

    // ADR 0013 D268
    @discardableResult
    static func writeStrip(_ frames: [Frame], named name: String) throws -> URL {
        let labelled = frames.map { frame in
            let ms = Int((frame.elapsed / .milliseconds(1)).rounded())
            return (label: ms == 0 ? "before" : "\(ms) ms", image: frame.image)
        }
        guard let sheet = Sheet.strip(title: name, frames: labelled) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try write(sheet, named: name)
    }

    @discardableResult
    static func write(_ sheet: CGImage, named name: String) throws -> URL {
        let root = URL(filePath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: ".build/motion-strip/\(name).png")
        try Sheet.write(sheet, to: url)
        return url
    }

    // ADR 0013 D269
    static func assertNoVisibleWindow(sourceLocation: SourceLocation = #_sourceLocation) {
        let visible = NSApplication.shared.windows.filter(\.isVisible)
        #expect(
            visible.isEmpty, "a window is visible: \(visible.map(\.debugDescription))",
            sourceLocation: sourceLocation)
    }

    private static func initialSize(_ size: Size) -> CGSize {
        switch size {
        case .fixed(let size): size
        case .width(let width): CGSize(width: width, height: 400)
        }
    }

    private static func settle(_ host: NSHostingView<AnyView>, size: Size, window: NSWindow) {
        for _ in 0..<settleTurns {
            if case .width(let width) = size {
                let height = ceil(host.fittingSize.height)
                if host.frame.size != CGSize(width: width, height: height) {
                    let frame = CGRect(x: 0, y: 0, width: width, height: max(height, 1))
                    window.setContentSize(frame.size)
                    host.frame = frame
                }
            }
            host.layoutSubtreeIfNeeded()
            pump(turn)
        }
        host.layoutSubtreeIfNeeded()
        standInForMaterials(in: host, appearance: window.effectiveAppearance)
        host.displayIfNeeded()
    }

    private static let showScrollBars = "AppleShowScrollBars"
    private static let whenScrolling = "WhenScrolling"
    private static let scrollerTurns = 200

    // ADR 0013 D436
    static func trackpadScrollers() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: showScrollBars) != whenScrolling {
            var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments[showScrollBars] = whenScrolling
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }
        guard NSScroller.preferredScrollerStyle != .overlay else { return }
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("AppleShowScrollBarsSettingChanged"), object: nil, userInfo: nil,
            deliverImmediately: true)
        for _ in 0..<scrollerTurns where NSScroller.preferredScrollerStyle != .overlay {
            pump(turn)
        }
    }

    // ADR 0013 D270
    private static func standInForMaterials(in view: NSView, appearance: NSAppearance) {
        for subview in view.subviews {
            if let effect = subview as? NSVisualEffectView, !effect.isHidden {
                effect.isHidden = true
                if effect.material == .selection {
                    let fill = NSView(frame: effect.frame)
                    fill.autoresizingMask = effect.autoresizingMask
                    fill.wantsLayer = true
                    appearance.performAsCurrentDrawingAppearance {
                        fill.layer?.backgroundColor =
                            (effect.isEmphasized
                            ? NSColor.selectedContentBackgroundColor
                            : NSColor.unemphasizedSelectedContentBackgroundColor).cgColor
                    }
                    fill.layer?.cornerRadius = selectionRadius
                    fill.layer?.cornerCurve = .continuous
                    view.addSubview(fill, positioned: .below, relativeTo: effect)
                }
                continue
            }
            standInForMaterials(in: subview, appearance: appearance)
        }
    }

    private static let selectionRadius: CGFloat = 5

    // ADR 0013 D271
    private static func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    // ADR 0011 D401
    static func draw(_ host: NSView, scale: Int = 1) -> NSImage {
        let bounds = host.bounds
        let width = Int(bounds.width.rounded()) * scale
        let height = Int(bounds.height.rounded()) * scale
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
        else { return NSImage(size: bounds.size) }
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        return image
    }
}

// ADR 0013 D272
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // ADR 0013 D273
    func drawAsKey() {
        becomeKey()
        becomeMain()
    }
}
