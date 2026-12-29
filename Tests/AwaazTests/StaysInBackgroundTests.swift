import Foundation

// ADR 0013 D35
nonisolated struct StaysInBackgroundTests {
    static let reviewed: [String: SourceScan.Review] = [
        "Awaaz/App/Presence.swift": .init(
            [
                "application.setActivationPolicy(.regular)",
                "NSApplication.shared.setActivationPolicy(.regular)",
            ],
            "applyPolicy only takes the Dock icon, with no activation, and only in an app that applies its policy, which an E2E run's does not; activateAsRegular takes it without activation when the flag is set (ADR 0013 D22)"
        ),
        "Awaaz/MenuBar/AwaazStatusItem.swift": .init(
            ["window.makeKeyAndOrderFront(nil)", "window.orderFrontRegardless()"],
            "the meeting panel takes the keys without activating the app, and its mark tag never takes them; an E2E test that opens the panel waits for it to close before it ends (ADR 0013 D415)"
        ),
        "Awaaz/Take/FocusReturn.swift": .init(
            ["guard activate() else { return false }"],
            "bringToFront calls the activate closure it is handed; returnFocus, which hands it over, checks the flag"
        ),
        "Awaaz/MenuBar/DropCard.swift": .init(
            ["orderFrontRegardless()"],
            "the saved card hangs the meeting panel, a non-activating panel, which takes no focus"
        ),
        "Awaaz/Take/CarryOutline.swift": .init(
            ["panel.orderFrontRegardless()"],
            "the carry outline is a non-activating panel, which takes no focus"
        ),
        "Awaaz/Preview/PreviewPanel.swift": .init(
            ["orderFrontRegardless()"], "the pill is a non-activating panel, which takes no focus"
        ),
    ]
}
