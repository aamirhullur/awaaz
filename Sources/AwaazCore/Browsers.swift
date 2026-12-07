/// The web browsers Awaaz knows, by bundle identifier, matched by prefix so their beta and nightly builds count.
public enum Browsers {
    /// The bundle identifier prefixes of the known browsers.
    public static let bundleIDs = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "net.imput.helium",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "app.zen-browser.zen",
        "company.thebrowser.dia", "org.chromium.Chromium",
    ]

    /// Whether `bundleID` is a known browser.
    public static func contains(_ bundleID: String) -> Bool {
        bundleIDs.contains { bundleID.hasPrefix($0) }
    }
}
