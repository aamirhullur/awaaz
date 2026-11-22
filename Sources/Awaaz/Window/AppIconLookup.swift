import AppKit

// ADR 0011 D316
enum AppIconLookup {
    private static var icons: [String: NSImage?] = [:]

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
