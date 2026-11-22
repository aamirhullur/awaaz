import Foundation
import os

enum Log {
    // ADR 0012 D29
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let context = Logger(subsystem: subsystem, category: "context")
}
