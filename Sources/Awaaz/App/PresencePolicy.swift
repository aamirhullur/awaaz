import AppKit

// ADR 0010 D45
nonisolated enum PresencePolicy {
    typealias ActivationPolicy = NSApplication.ActivationPolicy

    // ADR 0010 D46
    static func activationPolicy(showsInDock: Bool) -> ActivationPolicy {
        showsInDock ? .regular : .accessory
    }

    // ADR 0010 D47
    static func countsAsOpen(
        isTitled: Bool, isPanel: Bool, isVisible: Bool, isMiniaturized: Bool
    ) -> Bool {
        isTitled && !isPanel && (isVisible || isMiniaturized)
    }

    // ADR 0010 D48
    static func holdsMenuBar(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInMenuBar && !showsInDock
    }

    static func holdsDock(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInDock && !showsInMenuBar
    }

    // ADR 0010 D49
    static func launchShowsInMenuBar(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInMenuBar || !showsInDock
    }
}
