import Foundation
import os

extension Logger {
    // ADR 0012 D6
    nonisolated static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"

    nonisolated static let app = Logger(subsystem: subsystem, category: "app")

    nonisolated static let learn = Logger(subsystem: subsystem, category: "learn")
}
