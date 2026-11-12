import AppKit
import AwaazCore
import AwaazStore
import CryptoKit
import Foundation
import os

/// The end-to-end test launch: the Awaaz E2E bundle (script/build.sh with AWAAZ_FLAVOR=e2e,
/// its own bundle id, so its own defaults domain, grants and instance) started with
/// `--e2e <dir>` by Tests/AwaazE2ETests. Everything it keeps goes under that throwaway folder:
/// the store, the takes' audio and the key, which is a plain file there instead of the Secure
/// Enclave. Its defaults domain is wiped and seeded with the fixture. It never registers the
/// hotkey, the global shortcuts, the login item or the crash helper, never asks for a grant and
/// never touches Awaaz or Awaaz Dev's data. Its takes run on keys the harness posts, a tone,
/// fixed words and a pretend field (`TakeCoordinator.Parts.e2e`), never on the person's
/// keyboard, microphone, clipboard or app in front. Any other bundle ignores the flag, and the E2E
/// bundle refuses to run without it, so a test launch can never land in a real folder.
nonisolated enum E2EMode {
    /// The E2E bundle's id; it ends in `.dev`, so the build is the Dev flavor.
    static let bundleID = "com.razah.awaaz.e2e.dev"
    /// The launch flag that names the throwaway folder.
    static let flag = "--e2e"
    /// `--e2e-appearance light` or `dark` pins the app's appearance for screenshots.
    static let appearanceFlag = "--e2e-appearance"
    /// `--e2e-now <seconds since 1970>` is the moment the fixture is laid out around, so the
    /// test computes the same fixture the app seeds.
    static let nowFlag = "--e2e-now"
    /// `--e2e-export <absolute folder>` is where Export writes in an E2E run, with no panel.
    static let exportFlag = "--e2e-export"
    /// `--e2e-heard <words>` is what every take of an E2E run hears.
    static let heardFlag = "--e2e-heard"
    /// `--e2e-hold-to-talk` turns Tap to start and stop off in a fresh run, so a tap is a tap
    /// and a double tap locks, as the lock gesture's journeys need: it is on by default, and
    /// then every press locks.
    static let holdToTalkFlag = "--e2e-hold-to-talk"
    /// `--e2e-carry` lets a live check carry a take and drop it with real clicks: the focus
    /// and the click's field are read from the real apps through Accessibility, read only, so a
    /// take with nothing focused is carried and a click into a real box drops it. The drop still
    /// pastes only into `landingLog`, and nothing moves the focus. Never used by the E2E tests,
    /// which keep the pretend field.
    static let carryFlag = "--e2e-carry"
    /// What a take hears without `--e2e-heard`.
    static let defaultHeard = "hello from the end to end harness"

    /// The throwaway folder of this launch, nil for every launch that is not an E2E run.
    static let root: URL? = root(
        bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)

    /// Whether this launch is an E2E run.
    static var isActive: Bool { root != nil }

    /// Whether the app must never take the focus or order a window in front of another app's:
    /// every E2E run, which the harness drives in the background while the person works.
    static var staysInBackground: Bool { isActive }

    /// Whether this E2E run reads the real focus to carry and drop takes (`carryFlag`).
    static var carries: Bool { isActive && CommandLine.arguments.contains(carryFlag) }

    /// Whether this process is the E2E bundle, with or without the flag.
    static var isE2EBundle: Bool { Bundle.main.bundleIdentifier == bundleID }

    /// The folder `--e2e` names, honoured only in the E2E bundle and only as an absolute path.
    static func root(bundleID: String?, arguments: [String]) -> URL? {
        guard bundleID == Self.bundleID, AppFlavor(bundleID: bundleID) == .dev,
            let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1)
        else { return nil }
        let path = arguments[index + 1]
        guard path.hasPrefix("/"), path.count > 1 else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// The folder Export writes to without asking, nil for every launch that is not an E2E run
    /// started with `--e2e-export`.
    static let exportFolder: URL? = exportFolder(
        bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)

    /// The folder `--e2e-export` names, honoured only where `--e2e` is (the E2E bundle with a
    /// throwaway folder) and only as an absolute path.
    static func exportFolder(bundleID: String?, arguments: [String]) -> URL? {
        guard root(bundleID: bundleID, arguments: arguments) != nil,
            let index = arguments.firstIndex(of: exportFlag), arguments.indices.contains(index + 1)
        else { return nil }
        let path = arguments[index + 1]
        guard path.hasPrefix("/"), path.count > 1 else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// Where the store lives in an E2E run.
    static func storeDirectory(in root: URL) -> URL {
        root.appending(path: "store", directoryHint: .isDirectory)
    }

    /// Where an E2E run's takes land, one line per paste (`LandingLog`).
    static func landingLog(in root: URL) -> URL {
        root.appending(path: "landings.txt")
    }

    /// Where an E2E run writes how many takes its store holds (`noteStoredTakes`). Its first
    /// write says the run is ready, which the harness can read with no window on screen.
    static func storedTakesFile(in root: URL) -> URL {
        root.appending(path: "stored-takes.txt")
    }

    /// Writes how many takes `store` holds to `storedTakesFile`: once the fixture is seeded and
    /// the store handed out, while the hotkey already listens, and after each take is stored.
    /// Accessibility lists only the windows on the Space in front, so with a full-screen app
    /// there the harness cannot read the Takes page, and reads this instead.
    @MainActor static func noteStoredTakes(in store: TakeStore) {
        guard let root else { return }
        do {
            let count = try store.countTakes(startedBefore: .distantFuture)
            try Data("\(count)\n".utf8).write(to: storedTakesFile(in: root), options: .atomic)
        } catch {
            Logger.app.error("E2E stored takes not written: \(error)")
        }
    }

    /// The words every take hears: `--e2e-heard`, or `defaultHeard`.
    static func heard(arguments: [String] = CommandLine.arguments) -> String {
        guard let index = arguments.firstIndex(of: heardFlag), arguments.indices.contains(index + 1)
        else { return defaultHeard }
        return arguments[index + 1]
    }

    /// The fixture's moment: `--e2e-now`, or now.
    static func fixtureNow(arguments: [String] = CommandLine.arguments) -> Date {
        guard let index = arguments.firstIndex(of: nowFlag), arguments.indices.contains(index + 1),
            let seconds = TimeInterval(arguments[index + 1])
        else { return .now }
        return Date(timeIntervalSince1970: seconds)
    }

    /// The key that seals the throwaway store: random, kept in a plain file beside it so a
    /// relaunch on the same folder opens it again. Test data only.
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

    /// Run first thing in `main`: refuses an E2E bundle started without a folder, and gives a
    /// fresh run (no store yet) an empty defaults domain with the fixture's settings.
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
            if CommandLine.arguments.contains(holdToTalkFlag) {
                var settings = Settings()
                settings.tapsToToggle = false
                settings.save(to: .standard)
            }
            seedsFixture = true
        }
        Logger.app.notice("E2E run in \(root.path(percentEncoded: false), privacy: .public)")
    }

    /// Pins the appearance `--e2e-appearance` asks for, once AppKit is up.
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

    /// Whether this launch found no store and seeds the fixture once it is open.
    @MainActor static var seedsFixture = false

    /// Seeds the fixture into a fresh E2E store, laid out around `--e2e-now`.
    @MainActor static func seedIfFresh(_ store: TakeStore) {
        guard seedsFixture, let root else { return }
        seedsFixture = false
        do {
            try E2EFixture(now: fixtureNow()).seed(
                into: store, scratch: root.appending(path: "seed"))
            Logger.app.notice("E2E fixture seeded")
        } catch {
            Logger.app.error("E2E fixture failed: \(error)")
        }
    }

    /// Whether the login item stands registered in this E2E run: never really, only here.
    @MainActor static var launchAtLogin = false
}
