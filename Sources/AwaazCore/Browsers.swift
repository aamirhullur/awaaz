import Foundation

// ADR 0005 D13
/// The web browsers Awaaz knows: a listed one by bundle identifier, matched by prefix so its helpers, web apps, betas and nightlies count, or any Chromium browser by its bundle.
public enum Browsers {
    /// The bundle identifier prefixes of the listed browsers.
    public static let bundleIDs = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "net.imput.helium",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "app.zen-browser.zen",
        "company.thebrowser.dia", "org.chromium.Chromium",
    ]

    /// Whether `bundleID` is a listed browser or one of its helpers.
    public static func contains(_ bundleID: String) -> Bool {
        bundleIDs.contains { bundleID.hasPrefix($0) }
    }

    /// Whether the app `bundleID`, running from `app` when known, is a browser: listed, or a Chromium browser read from the outermost app bundle around `app`. Reads the disk; keep it off the main actor.
    public static func contains(_ bundleID: String, at app: URL?) -> Bool {
        if contains(bundleID) { return true }
        guard let app else { return false }
        return isChromium(outermostApp(around: app))
    }

    // ADR 0005 D13
    static func isChromium(_ app: URL) -> Bool {
        let files = FileManager.default
        let frameworks = app.appending(path: "Contents/Frameworks", directoryHint: .isDirectory)
        let names =
            (try? files.contentsOfDirectory(atPath: frameworks.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasSuffix(".framework") }.contains { name in
            let versions = frameworks.appending(
                path: "\(name)/Versions", directoryHint: .isDirectory)
            let each =
                (try? files.contentsOfDirectory(atPath: versions.path(percentEncoded: false))) ?? []
            return each.contains { version in
                files.isExecutableFile(
                    atPath: versions.appending(path: "\(version)/Helpers/app_mode_loader")
                        .path(percentEncoded: false))
            }
        }
    }

    static func outermostApp(around url: URL) -> URL {
        let parts = url.pathComponents
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return url }
        return URL(
            filePath: NSString.path(withComponents: Array(parts[...index])),
            directoryHint: .isDirectory)
    }
}
