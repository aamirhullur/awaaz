import Foundation
import os

/// The module's log and the take signposter shared with the other modules.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let takes = OSSignposter(subsystem: subsystem, category: "takes")
}
