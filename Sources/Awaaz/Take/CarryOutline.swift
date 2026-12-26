import AppKit
import AwaazCore
import AwaazInsert
import SwiftUI

@MainActor
protocol CarryOutlining: AnyObject {
    func start()
    func stop()
}

// ADR 0005 D15
@MainActor
final class CarryOutline: CarryOutlining {
    private let finder = AccessibilityLandingFinder()
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var isCarrying = false
    // ADR 0005 D16
    private var shown: CGRect?
    // ADR 0005 D17
    private var looking = false
    private var movedWhileLooking = false

    // ADR 0005 D252
    static let moves: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel,
    ]
    static let inset: CGFloat = -3

    func start() {
        stop()
        isCarrying = true
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: Self.moves,
            handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: Self.moves,
            handler: { [weak self] event in
                self?.refresh()
                return event
            })
        {
            monitors.append(local)
        }
        refresh()
    }

    func stop() {
        isCarrying = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        movedWhileLooking = false
        panel?.orderOut(nil)
        shown = nil
    }

    // ADR 0005 D18
    private func refresh() {
        guard isCarrying else { return }
        guard !looking else {
            movedWhileLooking = true
            return
        }
        guard let point = CGEvent(source: nil)?.location else { return }
        // ADR 0005 D19
        guard !OwnWindows.cover(point) else {
            show(nil)
            return
        }
        looking = true
        let finder = finder
        let own = ProcessInfo.processInfo.processIdentifier
        Task {
            let frame = await Blocking.run { finder.ringFrame(at: point, excluding: own) }
            looking = false
            guard isCarrying else { return }
            show(frame)
            if movedWhileLooking {
                movedWhileLooking = false
                refresh()
            }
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

// ADR 0011 D289
private struct CarryRing: View {
    var body: some View {
        let _ = BenchCount.hit("CarryRing")
        RoundedRectangle(cornerRadius: Brand.Panel.carryRingRadius, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: Brand.Panel.carryRingWidth)
    }
}
