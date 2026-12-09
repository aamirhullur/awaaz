import AppKit
import AwaazAudio
import AwaazCore
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import Foundation
import SwiftUI
import Synchronization

@testable import Awaaz

// ADR 0017 D46
nonisolated final class GrantAnswer: Sendable {
    private let answer = Mutex<Bool?>(true)

    func set(_ allowed: Bool?) {
        answer.withLock { $0 = allowed }
    }

    func check() async -> Bool? {
        answer.withLock { $0 }
    }
}

@MainActor
final class OpenedURLs {
    var urls: [URL] = []
}

// ADR 0013 D280
@MainActor
final class UIWorld {
    // ADR 0013 D281
    static let now: Date = {
        let components = DateComponents(year: 2026, month: 10, day: 6, hour: 18, minute: 30)
        return Calendar.current.date(from: components) ?? .distantPast
    }()

    static let shownStoreDirectory = URL(
        filePath: NSHomeDirectory() + "/Library/Application Support/Awaaz",
        directoryHint: .isDirectory)

    // ADR 0013 D323
    static let callApp = CallApp(bundleID: "us.zoom.xos", name: "Zoom")

    let fixture: E2EFixture
    let store: TakeStore
    let defaults: UserDefaults
    let appState: AppState
    let callTrack = FakeTrack()
    let youTrack = FakeTrack()
    // ADR 0017 D39
    let microphone = FakeInputUse()
    let systemAudio = GrantAnswer()
    let opened = OpenedURLs()
    private let directory: URL

    init(
        seeded: Bool = true, settings: AwaazCore.Settings = UIWorld.settings,
        englishDownload: EnglishDownload.Phase = .notNeeded,
        calendar: any MeetingCalendar = NoCalendar()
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
        let defaults = TestDefaults()
        E2EFixture.seedDefaults(defaults)
        self.defaults = defaults
        var meetingParts = MeetingCoordinator.Parts()
        meetingParts.callTrack = { [callTrack] _ in callTrack }
        meetingParts.youTrack = { [youTrack] _ in youTrack }
        meetingParts.inputUse = FakeInputUse([Self.callApp.bundleID])
        meetingParts.route = { .headphones }
        meetingParts.process = { _ in nil }
        meetingParts.systemAudio = systemAudio.check
        meetingParts.open = { [opened] in opened.urls.append($0) }
        var callParts = CallWatcher.Parts.quiet
        callParts.inputUse = microphone
        callParts.open = {
            [CallApp.OpenApp(pid: 1, bundleID: Self.callApp.bundleID, policy: .regular)]
        }
        callParts.name = { _ in Self.callApp.name }
        callParts.isBrowser = { _, _ in false }
        meetingParts.calendar = calendar
        appState = AppState(
            offscreen: store, settings: settings, defaults: defaults,
            storeDirectory: Self.shownStoreDirectory, englishDownload: englishDownload,
            meetingParts: meetingParts, callParts: callParts)
        appState.permissions.show(
            microphone: .granted, accessibility: .granted, speech: .installed,
            supportedLocales: Self.locales, globeKey: .doNothing)
        appState.microphones = { Self.microphones }
        appState.microphoneChanges = { AsyncStream { $0.finish() } }
    }

    static func run<Result>(
        seeded: Bool = true, settings: AwaazCore.Settings = UIWorld.settings,
        englishDownload: EnglishDownload.Phase = .notNeeded,
        calendar: any MeetingCalendar = NoCalendar(),
        _ body: (UIWorld) async throws -> Result
    ) async throws -> Result {
        try await AppClock.freeze(at: now) {
            let world = try UIWorld(
                seeded: seeded, settings: settings, englishDownload: englishDownload,
                calendar: calendar)
            defer { world.close() }
            return try await body(world)
        }
    }

    static let settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"))

    static let locales = ["en_US", "en_GB", "fr_FR", "de_DE", "hi_IN"].map(Locale.init(identifier:))

    static let microphones = [
        AudioDevice(
            id: 1, uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone", isDefault: true,
            transport: .builtIn),
        AudioDevice(
            id: 2, uid: "airpods-uid", name: "AirPods Pro", isDefault: false,
            transport: .bluetooth),
    ]

    // ADR 0013 D282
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

    var replacements: [DictionaryRow] {
        DictionaryRows.replacements(
            from: appState.vocabulary.vocabulary, records: appState.vocabulary.records)
    }

    func take(_ number: Int) -> HistoryRow? {
        let id = UUID(uuidString: String(format: "E2E00000-0000-4000-8000-%012d", number))
        return appState.history.rows.first { $0.id == id }
    }

    func environment<V: View>(_ view: V) -> some View {
        view
            .environment(appState)
            .defaultAppStorage(defaults)
    }

    private func close() {
        try? FileManager.default.removeItem(at: directory)
    }
}
