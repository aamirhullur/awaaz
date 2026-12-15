import AppKit
import SwiftUI

// ADR 0011 D316
enum AppIconLookup {
    private(set) static var icons: [String: NSImage?] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let known = icons[bundleID] { return known }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false))
        }
        icons[bundleID] = icon
        return icon
    }
}

// ADR 0013 D438
nonisolated struct AppIcons: Sendable {
    let lookup: @MainActor @Sendable (String) -> NSImage?

    static let workspace = AppIcons { AppIconLookup.icon(for: $0) }

    @MainActor func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        return lookup(bundleID)
    }
}

extension EnvironmentValues {
    @Entry var appIcons: AppIcons = .workspace
}
