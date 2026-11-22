import Foundation
import os

enum Log {
    // ADR 0012 D29
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let insert = Logger(subsystem: subsystem, category: "insert")
    static let watch = Logger(subsystem: subsystem, category: "watch")
    static let takes = OSSignposter(subsystem: subsystem, category: "takes")
}
