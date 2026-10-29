import Foundation
import os

/// The module's log and the take signposter shared across the pipeline.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let insert = Logger(subsystem: subsystem, category: "insert")
    static let watch = Logger(subsystem: subsystem, category: "watch")
    static let takes = OSSignposter(subsystem: subsystem, category: "takes")
}
