import AppKit

struct ProfileApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let url: URL?

    var id: String { bundleID }

    init(bundleID: String) {
        let url =
            bundleID.hasSuffix("*")
            ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        self.bundleID = bundleID
        self.url = url
        name = url.map(Self.displayName(of:)) ?? Self.fallbackName(for: bundleID)
    }

    var icon: NSImage? {
        url == nil ? nil : AppIconLookup.icon(for: bundleID)
    }

    static func fallbackName(for bundleID: String) -> String {
        let components = bundleID.split(separator: ".").map(String.init)
        guard components.last == "*" else { return components.last ?? bundleID }
        let owner = components.dropLast().last ?? bundleID
        return "Every \(owner) app"
    }

    static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
