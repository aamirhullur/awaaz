import AppKit
import ApplicationServices
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazStore
import CryptoKit
import Foundation
import os

// ADR 0013 D29
nonisolated enum E2EMode {
    // ADR 0013 D30
    static let bundleID = "com.razah.awaaz.e2e.dev"
    static let flag = "--e2e"
    static let appearanceFlag = "--e2e-appearance"
    // ADR 0013 D31
    static let nowFlag = "--e2e-now"
    // ADR 0013 D32
    static let exportFlag = "--e2e-export"
    static let heardFlag = "--e2e-heard"
    // ADR 0013 D33
    static let holdToTalkFlag = "--e2e-hold-to-talk"
    // ADR 0013 D34
    static let carryFlag = "--e2e-carry"
    static let answersOtherAppsFlag = "--e2e-answers-other-apps"
    static let meetNamesFlag = "--e2e-meet-names"
    // ADR 0013 D416
    static let readsFocusFlag = "--e2e-reads-focus"
    static let defaultHeard = "hello from the end to end harness"

    static let root: URL? = root(
        bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)

    static var isActive: Bool { root != nil }

    // ADR 0013 D35
    static var staysInBackground: Bool { isActive }

    static var carries: Bool { isActive && CommandLine.arguments.contains(carryFlag) }

    static var readsFocus: Bool { isActive && CommandLine.arguments.contains(readsFocusFlag) }

    static var isE2EBundle: Bool { Bundle.main.bundleIdentifier == bundleID }

    static func root(bundleID: String?, arguments: [String]) -> URL? {
        guard bundleID == Self.bundleID, AppFlavor(bundleID: bundleID) == .dev,
            let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1)
        else { return nil }
        let path = arguments[index + 1]
        guard path.hasPrefix("/"), path.count > 1 else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    static let exportFolder: URL? = exportFolder(
        bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)

    static func exportFolder(bundleID: String?, arguments: [String]) -> URL? {
        guard root(bundleID: bundleID, arguments: arguments) != nil,
            let index = arguments.firstIndex(of: exportFlag), arguments.indices.contains(index + 1)
        else { return nil }
        let path = arguments[index + 1]
        guard path.hasPrefix("/"), path.count > 1 else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    static func storeDirectory(in root: URL) -> URL {
        root.appending(path: "store", directoryHint: .isDirectory)
    }

    static func landingLog(in root: URL) -> URL {
        root.appending(path: "landings.txt")
    }

    // ADR 0013 D416
    static func pressReadLog(in root: URL) -> URL {
        root.appending(path: "press-reads.txt")
    }

    @MainActor static func notePressRead(_ line: String, in root: URL) {
        let file = pressReadLog(in: root)
        let app = NSApplication.shared
        let note =
            "\(Int(ProcessInfo.processInfo.systemUptime * 1000)) ms, active \(app.isActive), key window \(OwnWindows.keyWindow): \(line)\n"
        let before = (try? Data(contentsOf: file)) ?? Data()
        do {
            try (before + Data(note.utf8)).write(to: file, options: .atomic)
        } catch {
            Logger.app.error("E2E press read not written: \(error)")
        }
    }

    // ADR 0013 D416
    static func frontAccess(of pid: pid_t) async -> String {
        let (title, focus) = await AccessibilityRequests.ask(pid) {
            (SystemAccessibility().windowTitle(pid: pid), AccessibilityFocusReader().snapshot())
        }
        let trusted = AXIsProcessTrusted()
        return
            "asked app \(pid) by pid for its focused window: \(title == nil ? "none" : "one with a title"); asked system wide for the focused element: \(focus.map { "\($0.pid) \($0.role)" } ?? "none"); Awaaz trusted for Accessibility: \(trusted)"
    }

    // ADR 0013 D36
    static func storedTakesFile(in root: URL) -> URL {
        root.appending(path: "stored-takes.txt")
    }

    // ADR 0013 D37
    @MainActor static func noteStoredTakes(in store: TakeStore) {
        guard let root else { return }
        do {
            let count = try store.countTakes(startedBefore: .distantFuture)
            try Data("\(count)\n".utf8).write(to: storedTakesFile(in: root), options: .atomic)
        } catch {
            Logger.app.error("E2E stored takes not written: \(error)")
        }
    }

    static func heard(arguments: [String] = CommandLine.arguments) -> String {
        guard let index = arguments.firstIndex(of: heardFlag), arguments.indices.contains(index + 1)
        else { return defaultHeard }
        return arguments[index + 1]
    }

    static func fixtureNow(arguments: [String] = CommandLine.arguments) -> Date {
        guard let index = arguments.firstIndex(of: nowFlag), arguments.indices.contains(index + 1),
            let seconds = TimeInterval(arguments[index + 1])
        else { return .now }
        return Date(timeIntervalSince1970: seconds)
    }

    // ADR 0013 D38
    static func custody(in root: URL) throws -> InMemoryKeyCustody {
        let file = root.appending(path: "e2e.key")
        if let data = try? Data(contentsOf: file), data.count == DataKey.byteCount {
            return InMemoryKeyCustody(key: DataKey(bytes: SymmetricKey(data: data)))
        }
        let key = SymmetricKey(size: .bits256)
        try key.withUnsafeBytes { Data($0) }.write(to: file, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: Int(FolderLock.fileMode)],
            ofItemAtPath: file.path(percentEncoded: false))
        return InMemoryKeyCustody(key: DataKey(bytes: key))
    }

    // ADR 0013 D39
    @MainActor static func prepareLaunch() {
        if isE2EBundle, root == nil {
            Logger.app.fault("the E2E bundle needs --e2e <absolute folder>, quitting")
            exit(64)
        }
        guard let root else { return }
        let store = storeDirectory(in: root)
        if !FileManager.default.fileExists(atPath: store.path(percentEncoded: false)) {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
            E2EFixture.seedDefaults(UserDefaults.standard)
            let holds = CommandLine.arguments.contains(holdToTalkFlag)
            let answers = CommandLine.arguments.contains(answersOtherAppsFlag)
            let meetNames = CommandLine.arguments.contains(meetNamesFlag)
            if holds || answers || meetNames {
                var settings = Settings()
                settings.tapsToToggle = !holds
                settings.otherAppsMay = answers ? [.hearFiles, .readTakes] : []
                if meetNames { settings.otherAppsMay.insert(.meetNames) }
                settings.save(to: .standard)
            }
            seedsFixture = true
        }
        Logger.app.notice("E2E run in \(root.path(percentEncoded: false), privacy: .public)")
    }

    // ADR 0013 D40
    @MainActor static func applyAppearance() {
        guard isActive, let index = CommandLine.arguments.firstIndex(of: appearanceFlag),
            CommandLine.arguments.indices.contains(index + 1)
        else { return }
        switch CommandLine.arguments[index + 1] {
        case "dark": NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApplication.shared.appearance = NSAppearance(named: .aqua)
        default: break
        }
    }

    @MainActor static var seedsFixture = false

    @MainActor static func seedIfFresh(_ store: TakeStore) {
        guard seedsFixture, let root else { return }
        seedsFixture = false
        do {
            let long = CommandLine.arguments.contains(E2EFixture.longAppFlag)
            try E2EFixture(now: fixtureNow(), mail: long ? E2EFixture.longMail : E2EFixture.mail)
                .seed(into: store, scratch: root.appending(path: "seed"))
            Logger.app.notice("E2E fixture seeded")
        } catch {
            Logger.app.error("E2E fixture failed: \(error)")
        }
    }

    // ADR 0013 D41
    @MainActor static var launchAtLogin = false
}
