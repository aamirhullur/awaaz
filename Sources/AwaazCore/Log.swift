import Foundation
import os

/// The unified log for AwaazCore.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let core = Logger(subsystem: subsystem, category: "core")
}
