import AppKit

/// The apps the Add an app sheet offers: the ones open now, then every app installed in the
/// usual folders, each once, by name; the search narrows both by name or bundle id.
enum AppCatalog {
    /// One app on this Mac.
    struct Entry: Identifiable, Hashable, Sendable {
        let bundleID: String
        let name: String
        let url: URL?

        var id: String { bundleID }
    }

    /// Where the sheet reads its apps: this Mac, or a fixed list.
    enum Source {
        case system
        case fixed(running: [Entry], installed: [Entry])
    }

    /// What the sheet lists: the open apps, then the rest of the installed ones.
    struct Sections: Equatable {
        let running: [Entry]
        let installed: [Entry]

        var isEmpty: Bool { running.isEmpty && installed.isEmpty }

        /// Every entry in the order the sheet lists them.
        var all: [Entry] { running + installed }
    }

    /// The open apps first, each once, then the installed ones not open; each part by name, and
    /// both narrowed to `query` by name or bundle id.
    static func sections(running: [Entry], installed: [Entry], query: String) -> Sections {
        let openIDs = Set(running.map(\.bundleID))
        let open = unique(running).filter { matches($0, query) }.sorted(by: nameOrder)
        let unopened = unique(installed)
            .filter { !openIDs.contains($0.bundleID) && matches($0, query) }
            .sorted(by: nameOrder)
        return Sections(running: open, installed: unopened)
    }

    /// Whether `entry`'s name or bundle id contains `query`, ignoring case and diacritics; an
    /// empty query matches every app.
    static func matches(_ entry: Entry, _ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return entry.name.localizedStandardContains(query)
            || entry.bundleID.localizedStandardContains(query)
    }

    /// The regular apps open now, the Dock's apps, not agents or helpers.
    static func runningApps() -> [Entry] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bundleID = app.bundleIdentifier,
                bundleID != Bundle.main.bundleIdentifier
            else { return nil }
            let name =
                app.bundleURL.map(ProfileApp.displayName(of:)) ?? app.localizedName ?? bundleID
            return Entry(bundleID: bundleID, name: name, url: app.bundleURL)
        }
    }

    /// The apps in /Applications, /System/Applications, their Utilities and ~/Applications. Reads
    /// the disk, so it runs off the main actor.
    nonisolated static func installedApps() -> [Entry] {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let folders = [
            URL(filePath: "/Applications", directoryHint: .isDirectory),
            URL(filePath: "/Applications/Utilities", directoryHint: .isDirectory),
            URL(filePath: "/System/Applications", directoryHint: .isDirectory),
            URL(filePath: "/System/Applications/Utilities", directoryHint: .isDirectory),
            home.appending(path: "Applications", directoryHint: .isDirectory),
        ]
        return folders.flatMap { folder in
            let urls =
                (try? fileManager.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]))
                ?? []
            return urls.compactMap { url -> Entry? in
                guard url.pathExtension == "app",
                    let bundleID = Bundle(url: url)?.bundleIdentifier
                else { return nil }
                let name = fileManager.displayName(atPath: url.path(percentEncoded: false))
                return Entry(
                    bundleID: bundleID,
                    name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url)
            }
        }
    }

    private static func unique(_ entries: [Entry]) -> [Entry] {
        var seen = Set<String>()
        return entries.filter { seen.insert($0.bundleID).inserted }
    }

    private static func nameOrder(_ lhs: Entry, _ rhs: Entry) -> Bool {
        lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
