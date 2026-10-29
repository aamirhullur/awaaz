import Foundation
import os

extension Logger {
    /// The unified log subsystem shared by every module: the bundle id, so Awaaz logs under
    /// com.razah.awaaz and Awaaz Dev under com.razah.awaaz.dev.
    nonisolated static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"

    /// The app target's log: menu bar, windows, coordinator wiring.
    nonisolated static let app = Logger(subsystem: subsystem, category: "app")

    /// Learning from fixes: every candidate's decision, and what the notice did.
    nonisolated static let learn = Logger(subsystem: subsystem, category: "learn")
}
