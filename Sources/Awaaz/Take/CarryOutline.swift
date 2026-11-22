import AppKit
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
    private var timer: Timer?
    // ADR 0005 D16
    private var shown: CGRect?
    // ADR 0005 D17
    private var looking = false

    static let interval: TimeInterval = 0.1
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

    // ADR 0005 D18
    private func refresh() {
        guard !looking, timer != nil, let point = CGEvent(source: nil)?.location else { return }
        // ADR 0005 D19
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

// ADR 0011 D289
private struct CarryRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Brand.Panel.carryRingRadius, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: Brand.Panel.carryRingWidth)
    }
}
