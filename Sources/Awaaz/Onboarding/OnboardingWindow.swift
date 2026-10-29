import AppKit
import SwiftUI

/// The 560 by 480 first launch window, not resizable, with a transparent title bar. It hosts the
/// guided first take until that is completed once, and Something changed after. The grants are
/// read again whenever it becomes key, so a change made in System Settings shows without a
/// relaunch.
final class OnboardingWindow: NSWindow, NSWindowDelegate {
    private let model: OnboardingModel
    /// The launch argument, used by the first showing only.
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
        // The content runs under the transparent title bar, so the window is the 560 by 480 the
        // mockup draws, traffic lights inside it. A hosting view that is the content view sizes
        // the window to its content below the title bar, so it sits in a plain view instead.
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

    /// Starts a showing unless one is under way, centres the window and brings it in front of
    /// every app's windows. A menu bar app is rarely the active app, and an inactive app's
    /// windows stay behind the active one otherwise.
    func show() {
        if !isVisible {
            model.begin(launch: launch)
            launch = nil
            center()
        }
        // An E2E run never activates or puts a window over the person's apps.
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
