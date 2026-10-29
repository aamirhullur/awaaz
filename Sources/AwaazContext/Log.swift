import Foundation
import os

/// The module's log.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let context = Logger(subsystem: subsystem, category: "context")
}
