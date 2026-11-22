import AwaazCore
import AwaazStore
import Foundation
import OSLog
import Observation

// ADR 0005 D10
@Observable
final class BoxesModel {
    private(set) var memory = BoxMemory()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger.app
    // ADR 0007 D22
    @ObservationIgnored var store: TakeStore? {
        didSet { attach() }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func record(_ print: BoxPrint, app bundleID: String, name: String?, at date: Date = .now) {
        guard !Self.neverLearns(bundleID) else { return }
        memory.record(print, app: bundleID, name: name, at: date)
        persist(bundleID)
    }

    func trusted(for bundleID: String) -> [BoxPrint] {
        Self.neverLearns(bundleID) ? [] : memory.trusted(for: bundleID)
    }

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

    // ADR 0007 D23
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

    // ADR 0005 D11
    static let codeEditors: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",  // ADR 0005 D12
        "dev.zed.Zed", "com.jetbrains.intellij", "com.sublimetext.4",
    ]

    // ADR 0005 D13
    static let browsers =
        NeverMuteList.browsers + ["company.thebrowser.dia", "org.chromium.Chromium"]

    static func isBrowser(_ bundleID: String) -> Bool {
        browsers.contains { bundleID.hasPrefix($0) }
    }

    static func key(bundleID: String, site: String) -> String {
        "\(bundleID)#\(site)"
    }

    static func bundleID(ofKey key: String) -> String {
        String(key.split(separator: "#", maxSplits: 1).first ?? Substring(key))
    }

    static func siteName(_ host: String) -> String {
        var name = host
        for prefix in ["www.", "app."] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        return name
    }

    // ADR 0005 D14
    static func neverLearns(_ key: String) -> Bool {
        let bundleID = bundleID(ofKey: key)
        if codeEditors.contains(bundleID) { return true }
        let resolver = AppProfileResolver(profiles: [.terminal])
        return resolver.profile(for: bundleID).id == AppProfile.terminal.id
    }
}
