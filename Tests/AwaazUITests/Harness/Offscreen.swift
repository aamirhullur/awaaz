import AppKit
import SwiftUI
import Testing

@testable import Awaaz

/// Renders a SwiftUI view without ever putting a window on screen: the view is hosted in an
/// NSHostingView inside a borderless window that is never ordered in (so Lists, which need a
/// window to lay out their rows, draw, and there is no title bar to offset the content), laid
/// out, given a few turns of the main run loop for its tasks and appear actions, and drawn with
/// `cacheDisplay(in:to:)` into a bitmap at 1x. The window draws as the key window of an active
/// app, as the person sees it (see `ActiveWindow`). Nothing here activates the process, makes a
/// window key in the app's eyes or orders one front, and every render checks that no window of
/// the process is visible afterwards.
@MainActor
enum Offscreen {
    /// Light or dark, set on the window, the hosting view and SwiftUI's color scheme.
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

    /// How big the render is: a fixed size, as a window is, or a fixed width and the view's own
    /// height, as a sheet or the Settings window is.
    enum Size: Sendable {
        case fixed(CGSize)
        case width(CGFloat)
    }

    /// The locale every render uses, whatever the Mac's, for the parts SwiftUI formats.
    static let locale = Locale(identifier: "en_US")

    /// How many layout passes and run loop turns a render gets before it is drawn: enough for
    /// `.task` and `.onAppear` work and the List rows they fill.
    private static let settleTurns = 6
    private static let turn: TimeInterval = 0.005

    /// The view hosted and laid out, for a render or an accessibility walk; `body` runs while
    /// it is up, then the window is closed and released.
    static func host<V: View, Result>(
        _ view: V, size: Size, appearance: Appearance,
        _ body: (NSHostingView<AnyView>) throws -> Result
    ) rethrows -> Result {
        let root = AnyView(
            view
                .environment(\.locale, locale)
                .environment(\.calendar, AppClock.calendar)
                .environment(\.timeZone, AppClock.calendar.timeZone)
                .environment(\.colorScheme, appearance.colorScheme)
                // The paper a window's container background paints; a borderless window has
                // none of its own.
                .background(Brand.Color.background))
        let host = NSHostingView(rootView: root)
        host.appearance = appearance.appearance
        let frame = CGRect(origin: .zero, size: initialSize(size))
        // Borderless and deferred: never ordered in, never on screen.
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

    /// The view drawn at 1x.
    static func image<V: View>(_ view: V, size: Size, appearance: Appearance) -> NSImage {
        host(view, size: size, appearance: appearance) { host in
            draw(host)
        }
    }

    /// One picture of a motion, and how long after the change it was drawn.
    struct Frame {
        let elapsed: Duration
        let image: CGImage
    }

    /// The view drawn at 1x before `change`, then about every `interval` for `span` after it,
    /// so a motion can be read frame by frame. The times are wall clock: a frame lands where the
    /// run loop let it, so what one frame shows mid-flight differs from run to run; only the
    /// last frame, once the motion has settled, is the same each time.
    static func frames<V: View>(
        of view: V, size: Size, appearance: Appearance, change: () -> Void,
        every interval: Duration = .milliseconds(20), for span: Duration = .milliseconds(300)
    ) -> [Frame] {
        host(view, size: size, appearance: appearance) { host in
            var frames = [frame(of: host, at: .zero)]
            let clock = ContinuousClock()
            let start = clock.now
            change()
            while clock.now - start < span {
                pump(interval / .seconds(1))
                host.layoutSubtreeIfNeeded()
                frames.append(frame(of: host, at: clock.now - start))
            }
            return frames.compactMap(\.self)
        }
    }

    private static func frame(of host: NSView, at elapsed: Duration) -> Frame? {
        draw(host).cgImage(forProposedRect: nil, context: nil, hints: nil).map {
            Frame(elapsed: elapsed, image: $0)
        }
    }

    /// Writes `frames` as a strip to `.build/motion-strip/<name>.png` in the package, the
    /// format `script/motion-strip.sh` writes, and returns its path.
    @discardableResult
    static func writeStrip(_ frames: [Frame], named name: String) throws -> URL {
        // This file is Tests/AwaazUITests/Harness/Offscreen.swift in the package.
        let root = URL(filePath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: ".build/motion-strip/\(name).png")
        let labelled = frames.map { frame in
            let ms = Int((frame.elapsed / .milliseconds(1)).rounded())
            return (label: ms == 0 ? "before" : "\(ms) ms", image: frame.image)
        }
        guard let sheet = Sheet.strip(title: name, frames: labelled) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try Sheet.write(sheet, to: url)
        return url
    }

    /// Fails the running test if any window of this process is visible: the suite must never
    /// put one on screen.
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

    /// Lays the view out and turns the run loop until its tasks have run, sizing a width-only
    /// render to the height the view asks for.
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

    /// `cacheDisplay` cannot draw a visual effect view, which comes out black, so each one is
    /// hidden: a selection material, a List's selected row, gets a plain rounded fill in the
    /// colour AppKit gives it, the accent while the list has the focus and the quiet grey
    /// otherwise; any other material lets what is behind it show.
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

    /// The corner radius of a sidebar List's selected row.
    private static let selectionRadius: CGFloat = 5

    /// One turn of the main run loop, so SwiftUI's tasks and transactions run. Synchronous on
    /// purpose: a render is one piece of main actor work.
    private static func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The hosting view's pixels at one pixel a point.
    private static func draw(_ host: NSView) -> NSImage {
        let bounds = host.bounds
        let width = Int(bounds.width.rounded())
        let height = Int(bounds.height.rounded())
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

/// The offscreen window, drawn as the key and main window of an active app, so switches,
/// segmented controls, sliders and the default button show the accent rather than the grey of
/// a window behind another app. AppKit and SwiftUI read that state from `isKeyWindow` and
/// `isMainWindow` and from the key and main notifications, so the window answers yes and is
/// told it became key and main. Neither touches the app: `NSApplication.keyWindow` and
/// `mainWindow` stay nil, the process stays inactive, and nothing is ordered in.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Tells the window and its views it is key and main, without asking the app to make it so.
    func drawAsKey() {
        becomeKey()
        becomeMain()
    }
}
