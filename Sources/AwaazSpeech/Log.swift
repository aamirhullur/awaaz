import Foundation
import os

enum Log {
    // ADR 0012 D29
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let speech = Logger(subsystem: subsystem, category: "speech")
    static let takes = OSSignposter(subsystem: subsystem, category: "takes")
}
