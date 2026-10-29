import AwaazCore
import AwaazStore
import Foundation
import OSLog
import Observation

/// The boxes awaaz has learned takes go into, per app, and per site in a browser, kept in the
/// encrypted store. The coordinator records each paste and asks for an app's boxes when nothing
/// has focus; Settings lists them with Forget. Until the store opens, what is learned is kept
/// in memory and written once it does.
@Observable
final class BoxesModel {
    private(set) var memory = BoxMemory()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger.app
    /// The store, once open: the remembered boxes are read from it, and an earlier build's
    /// boxes in plain preferences move into it.
    @ObservationIgnored var store: TakeStore? {
        didSet { attach() }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Counts a paste into `print` in the app `bundleID`; terminals and code editors are skipped.
    func record(_ print: BoxPrint, app bundleID: String, name: String?, at date: Date = .now) {
        guard !Self.neverLearns(bundleID) else { return }
        memory.record(print, app: bundleID, name: name, at: date)
        persist(bundleID)
    }

    /// The boxes of `bundleID` a take may land in, most used first.
    func trusted(for bundleID: String) -> [BoxPrint] {
        Self.neverLearns(bundleID) ? [] : memory.trusted(for: bundleID)
    }

    /// Forgets what was learned in `bundleID`.
    func forget(_ bundleID: String) {
        memory.forget(bundleID)
        persist(bundleID)
    }

    private func persist(_ key: String) {
        do {
            try store?.saveBoxes(key, from: memory)
        } catch {
            logger.error("remembered boxes not saved: \(error)")
        }
    }

    /// Moves boxes from an earlier build's preferences into the store, then reads the store,
    /// keeping anything learned before it opened.
    private func attach() {
        guard let store else { return }
        do {
            if let legacy = BoxMemory.legacy(in: defaults) {
                for key in legacy.boxes.keys { try store.saveBoxes(key, from: legacy) }
            }
            defaults.removeObject(forKey: BoxMemory.legacyDefaultsKey)
            for key in memory.boxes.keys { try store.saveBoxes(key, from: memory) }
            memory = try store.boxMemory()
        } catch {
            logger.error("remembered boxes not read: \(error)")
        }
    }

    /// Code editors, which have many text boxes and no one box a take belongs in.
    static let codeEditors: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",  // Cursor
        "dev.zed.Zed", "com.jetbrains.intellij", "com.sublimetext.4",
    ]

    /// Browsers, whose boxes are remembered per site: the Never mute list's, and Arc's
    /// successor Dia.
    static let browsers =
        NeverMuteList.browsers + ["company.thebrowser.dia", "org.chromium.Chromium"]

    static func isBrowser(_ bundleID: String) -> Bool {
        browsers.contains { bundleID.hasPrefix($0) }
    }

    /// The memory key for a site in a browser: the browser's id, then the host.
    static func key(bundleID: String, site: String) -> String {
        "\(bundleID)#\(site)"
    }

    /// The app a memory key belongs to.
    static func bundleID(ofKey key: String) -> String {
        String(key.split(separator: "#", maxSplits: 1).first ?? Substring(key))
    }

    /// A site as the Settings list and the pill name it: app.slack.com reads as slack.com;
    /// the list shows the browser's icon beside it.
    static func siteName(_ host: String) -> String {
        var name = host
        for prefix in ["www.", "app."] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        return name
    }

    /// Terminals and code editors never learn a box: a wrong paste costs most there.
    static func neverLearns(_ key: String) -> Bool {
        let bundleID = bundleID(ofKey: key)
        if codeEditors.contains(bundleID) { return true }
        let resolver = AppProfileResolver(profiles: [.terminal])
        return resolver.profile(for: bundleID).id == AppProfile.terminal.id
    }
}
