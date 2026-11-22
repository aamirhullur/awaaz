import AppKit
import SwiftUI

// ADR 0010 D64
final class OnboardingWindow: NSWindow, NSWindowDelegate {
    private let model: OnboardingModel
    private var launch = OnboardingLaunch.current

    init(appState: AppState) {
        model = OnboardingModel(appState: appState)
        super.init(
            contentRect: CGRect(origin: .zero, size: Brand.Window.onboardingSize),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "awaaz"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        backgroundColor = NSColor(Brand.Color.background)
        // ADR 0010 D65
        let host = NSHostingView(rootView: OnboardingView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        let container = NSView(frame: CGRect(origin: .zero, size: Brand.Window.onboardingSize))
        host.frame = container.bounds
        container.addSubview(host)
        contentView = container
        model.close = { [weak self] in self?.close() }
        delegate = self
    }

    // ADR 0010 D66
    func show() {
        if !isVisible {
            model.begin(launch: launch)
            launch = nil
            center()
        }
        // ADR 0013 D67
        if E2EMode.staysInBackground {
            orderBack(nil)
            return
        }
        NSApplication.shared.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        Task {
            await model.refresh()
        }
    }
}
