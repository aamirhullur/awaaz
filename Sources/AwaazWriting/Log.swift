import Foundation
import os

/// The unified log for AwaazWriting.
enum Log {
    /// The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let writing = Logger(subsystem: subsystem, category: "writing")
}
