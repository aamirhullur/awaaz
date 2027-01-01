import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@MainActor @Suite struct E2ETakeTests {
    @Test func aBurstSurvivesTheNotificationPayload() {
        let keys = PostedKeys([
            .init(key: .press, time: 1), .init(key: .otherKey, time: 1.02),
            .init(key: .release, time: 1.05), .init(key: .escape, time: 1.1),
        ])
        #expect(PostedKeys(userInfo: keys.userInfo) == keys)
    }

    @Test func aPayloadThatIsNotAWholeBurstIsNoKeys() {
        let payloads: [[AnyHashable: Any]?] = [
            nil, [:], ["keys": [String](), "times": [Double]()],
            ["keys": ["press", "release"], "times": [1.0]],
            ["keys": ["press", "wiggle"], "times": [1.0, 2.0]],
            ["keys": "press", "times": 1.0],
        ]
        for userInfo in payloads {
            #expect(PostedKeys(userInfo: userInfo) == nil, "\(String(describing: userInfo))")
        }
    }

    @Test func theHeardWordsComeFromTheLaunchFlag() {
        #expect(E2EMode.heard(arguments: ["--e2e-heard", "hello there"]) == "hello there")
        #expect(E2EMode.heard(arguments: []) == E2EMode.defaultHeard)
        #expect(E2EMode.heard(arguments: ["--e2e-heard"]) == E2EMode.defaultHeard)
    }

    @Test func theRecognizerHearsItsWordsOneSessionAtATime() async throws {
        let recognizer = FixedRecognizer(words: "hello there")
        var updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: []
        )
        .makeAsyncIterator()
        #expect(try await updates.next()?.committed == "hello there")
        await #expect(throws: RecognitionError.alreadyRunning) {
            _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        }
        #expect(try await recognizer.finish() == "hello there")
        #expect(try await updates.next() == nil)
        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.cancel()
    }

    @Test func theToneRunsUntilStoppedOnOneDevice() async throws {
        let capture = ToneCapture(seconds: 1)
        let stream = try await capture.start(device: nil)
        await #expect(throws: CaptureError.alreadyRunning) {
            _ = try await capture.start(device: nil)
        }
        #expect(await capture.stop() == CaptureSummary(device: ToneCapture.device))
        var buffers = 0
        for await _ in stream { buffers += 1 }
        #expect(buffers == 10)
        #expect(await capture.stop() == nil)
    }

    @Test func aPasteLandsInTheLogAndLeavesTheClipboardAlone() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "landings.txt")
        let clipboard = PasteLog()
        let log = LandingLog(file: file)
        let paster = Paster(events: log, pasteboard: log.pasteboard, copyPasteboard: clipboard)
        _ = try paster.paste("first take", context: TakeContext())
        _ = try paster.paste("two\nlines", context: TakeContext())
        #expect(LandingLog.lines(in: file) == ["first take", "two\nlines"])
        #expect(clipboard.texts.isEmpty)
        try paster.copy("left on the clipboard")
        try paster.copyAsText("copied from the menu")
        #expect(clipboard.texts == ["left on the clipboard", "copied from the menu"])
        #expect(LandingLog.lines(in: file).count == 2)
    }

    @Test func aLockedTakeOnTheE2EPartsLandsInTheLogAndIsStored() async throws {
        let root = try Self.folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(
                directory: E2EMode.storeDirectory(in: root), custody: InMemoryKeyCustody())
            let key = PostedHotkey(hotkey: HotkeyTakeTests.hotkey)
            let clock = TestClock()
            defer { clock.stop() }
            var parts = TakeCoordinator.Parts()
            parts.e2e(root: root, heard: "hello there")
            parts.hotkey = { _, _ in key }
            parts.clock = clock
            let preview = PreviewModel()
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(),
                vocabulary: VocabularyModel(),
                settings: Settings(
                    hotkey: HotkeyTakeTests.hotkey, locale: Locale(identifier: "en_US"),
                    saveAudio: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            coordinator.startHotkey()
            defer { coordinator.stopHotkey() }
            let start = 100.0
            key.post(
                PostedKeys([
                    .init(key: .press, time: start), .init(key: .release, time: start + 0.05),
                    .init(key: .press, time: start + 0.1), .init(key: .release, time: start + 0.15),
                ]))
            #expect(await eventually { preview.isShown && preview.showsLockBadge })
            key.post(
                PostedKeys([
                    .init(key: .press, time: start + 5), .init(key: .release, time: start + 5.05),
                ]))
            #expect(await eventually { (try? store.takes(limit: 10).count) == 1 })
            let landed = LandingLog.lines(in: E2EMode.landingLog(in: root))
            #expect(landed.count == 1)
            #expect(landed.first?.localizedCaseInsensitiveContains("hello there") == true)
            #expect(try store.takes(limit: 1).first?.appName == E2EOutside.app.name)
            #expect(await eventually { !coordinator.hasTakeInFlight && !key.watchesKeys })
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-e2e-take-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
