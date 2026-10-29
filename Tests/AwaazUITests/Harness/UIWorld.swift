import AwaazAudio
import AwaazCore
import AwaazSpeech
import AwaazStore
import Foundation
import SwiftUI

@testable import Awaaz

/// One test's app, offscreen: a store in a temporary folder sealed with a key held in memory,
/// seeded with the E2E fixture (takes over three days in four apps, two that did not land, one
/// with audio, learned and typed words, snippets, a never learn pair and a TextEdit profile), a
/// defaults suite of its own, and an `AppState` made with `init(offscreen:)` that starts nothing.
/// The grants, the speech model, the Globe key and the microphones are fixed, so nothing on
/// this Mac shows through. Made and used inside `UIWorld.run`, which freezes the clock.
@MainActor
final class UIWorld {
    /// The moment every test runs at: Tuesday 6 October 2026, 6:30 PM on this Mac's clock, so the
    /// fixture's takes sit at the same clock times in any time zone.
    static let now: Date = {
        let components = DateComponents(year: 2026, month: 10, day: 6, hour: 18, minute: 30)
        return Calendar.current.date(from: components) ?? .distantPast
    }()

    /// What the Privacy page names as the store's folder.
    static let shownStoreDirectory = URL(
        filePath: NSHomeDirectory() + "/Library/Application Support/Awaaz",
        directoryHint: .isDirectory)

    let fixture: E2EFixture
    let store: TakeStore
    let defaults: UserDefaults
    let appState: AppState
    private let directory: URL
    private let suiteName: String

    /// A world on the fixture, or on an empty store when `seeded` is false, with the English
    /// model's download showing `englishDownload`.
    init(
        seeded: Bool = true, settings: AwaazCore.Settings = UIWorld.settings,
        englishDownload: EnglishDownload.Phase = .notNeeded
    ) throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "awaaz-ui-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
        fixture = E2EFixture(now: Self.now, calendar: AppClock.calendar)
        if seeded {
            try fixture.seed(into: store, scratch: directory.appending(path: "seed"))
        }
        self.store = store
        // A path names a suite in the temporary folder: a plain name left an empty plist in
        // ~/Library/Preferences for every test, removePersistentDomain or not.
        suiteName = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        E2EFixture.seedDefaults(defaults)
        self.defaults = defaults
        appState = AppState(
            offscreen: store, settings: settings, defaults: defaults,
            storeDirectory: Self.shownStoreDirectory, englishDownload: englishDownload)
        appState.permissions.show(
            microphone: .granted, accessibility: .granted, speech: .installed,
            supportedLocales: Self.locales, globeKey: .doNothing)
        appState.microphones = { Self.microphones }
        appState.microphoneChanges = { AsyncStream { $0.finish() } }
    }

    /// Runs `body` in a fresh world with the clock frozen at `now`, and removes the world's
    /// folder and defaults afterwards.
    static func run<Result>(
        seeded: Bool = true, settings: AwaazCore.Settings = UIWorld.settings,
        englishDownload: EnglishDownload.Phase = .notNeeded,
        _ body: (UIWorld) async throws -> Result
    ) async throws -> Result {
        try await AppClock.freeze(at: now) {
            let world = try UIWorld(
                seeded: seeded, settings: settings, englishDownload: englishDownload)
            defer { world.close() }
            return try await body(world)
        }
    }

    /// The settings every world starts with: the shipped ones, in English.
    static let settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"))

    /// The languages the Models tab offers.
    static let locales = ["en_US", "en_GB", "fr_FR", "de_DE", "hi_IN"].map(Locale.init(identifier:))

    /// The microphones the Microphone tab lists: the built-in one, in use, and AirPods.
    static let microphones = [
        AudioDevice(
            id: 1, uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone", isDefault: true,
            transport: .builtIn),
        AudioDevice(
            id: 2, uid: "airpods-uid", name: "AirPods Pro", isDefault: false,
            transport: .bluetooth),
    ]

    /// The apps the Add an app chooser offers, system apps whose icons every Mac has.
    static let catalog = AppCatalog.Source.fixed(
        running: [
            AppCatalog.Entry(bundleID: "com.apple.Safari", name: "Safari", url: nil),
            AppCatalog.Entry(bundleID: "com.apple.TextEdit", name: "TextEdit", url: nil),
        ],
        installed: [
            AppCatalog.Entry(bundleID: "com.apple.iCal", name: "Calendar", url: nil),
            AppCatalog.Entry(bundleID: "com.apple.mail", name: "Mail", url: nil),
            AppCatalog.Entry(bundleID: "com.apple.Notes", name: "Notes", url: nil),
            AppCatalog.Entry(bundleID: "com.apple.Terminal", name: "Terminal", url: nil),
        ])

    /// The store's Replacements rows, as the Dictionary page reads them.
    var replacements: [DictionaryRow] {
        DictionaryRows.replacements(
            from: appState.vocabulary.vocabulary, records: appState.vocabulary.records)
    }

    /// The fixture's take with this number, `E2E00000-...-000000000004` for 4.
    func take(_ number: Int) -> HistoryRow? {
        let id = UUID(uuidString: String(format: "E2E00000-0000-4000-8000-%012d", number))
        return appState.history.rows.first { $0.id == id }
    }

    /// Lets the Settings window's tab and other `@AppStorage` reads use this world's defaults.
    func environment<V: View>(_ view: V) -> some View {
        view
            .environment(appState)
            .defaultAppStorage(defaults)
    }

    private func close() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
}
