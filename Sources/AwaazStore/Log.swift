import Foundation
import os

/// The module's logger, one category for the whole store.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let store = Logger(subsystem: subsystem, category: "store")
}
