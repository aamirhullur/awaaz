import AppKit
import AwaazInsert
import SwiftUI

/// Shows where a carried take will drop: a ring around the text box under the pointer, in
/// whichever app, redrawn ten times a second while the take is carried and gone otherwise.
@MainActor
protocol CarryOutlining: AnyObject {
    func start()
    func stop()
}

/// The ring as a borderless panel above every window, on every Space, that never takes a click
/// or the focus: the click goes through to the box under it.
@MainActor
final class CarryOutline: CarryOutlining {
    private let finder = AccessibilityLandingFinder()
    private var panel: NSPanel?
    private var timer: Timer?
    /// The box the ring is around, in AppKit screen coordinates, so an unchanged box is not
    /// laid out again.
    private var shown: CGRect?
    /// Whether a lookup is still out; a slow app skips refreshes rather than queueing them.
    private var looking = false

    static let interval: TimeInterval = 0.1
    /// How far the ring sits outside the box.
    static let inset: CGFloat = -3

    func start() {
        stop()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        shown = nil
    }

    /// Looks up the box under the pointer off the main thread, which keeps the pill and the
    /// hotkey however slowly the app under the pointer answers, then moves the ring.
    private func refresh() {
        guard !looking, timer != nil, let point = CGEvent(source: nil)?.location else { return }
        // Awaaz's own window is never hit tested (`OwnWindows`), and has no box to ring.
        guard !OwnWindows.cover(point) else {
            show(nil)
            return
        }
        looking = true
        let finder = finder
        let own = ProcessInfo.processInfo.processIdentifier
        Task {
            let frame = await Task.detached { finder.ringFrame(at: point, excluding: own) }.value
            looking = false
            guard timer != nil else { return }
            show(frame)
        }
    }

    private func show(_ frame: CGRect?) {
        guard let frame else {
            panel?.orderOut(nil)
            shown = nil
            return
        }
        let box = frame.insetBy(dx: Self.inset, dy: Self.inset)
        guard box != shown else { return }
        shown = box
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrame(box, display: true)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.sharingType = .none
        panel.contentView = NSHostingView(rootView: CarryRing())
        return panel
    }
}

/// The ring itself, in the system accent so it reads as a target in any app.
private struct CarryRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Brand.Panel.carryRingRadius, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: Brand.Panel.carryRingWidth)
    }
}
