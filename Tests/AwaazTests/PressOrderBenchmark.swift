import AppKit
import ApplicationServices
import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Foundation
import Synchronization
import Testing

@testable import Awaaz

nonisolated final class StampedCapture: AudioCapturing {
    private let fake = FakeCapture()
    private let asked = Mutex<UInt64?>(nil)

    var askedAt: UInt64? { asked.withLock { $0 } }
    func forget() { asked.withLock { $0 = nil } }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        asked.withLock { $0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
        return try await fake.start(device: device)
    }

    func stop() async -> CaptureSummary? { await fake.stop() }
}

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct PressOrderBenchmark {
    final class Way {
        var gives = false
    }

    @Test func theDictionaryIsKept() {
        let english = Locale(identifier: "en_US")
        for count in [50, 300, 2000] {
            let vocabulary = Vocabulary(
                words: (0..<count).map(PressBenchmark.word),
                replacements: (0..<count / 2).map {
                    Replacement(
                        spoken: "\(PressBenchmark.word($0)) said",
                        written: PressBenchmark.word($0 + 5000))
                })
            var kept: LineDictionary?
            var made: [UInt64] = []
            var reused: [UInt64] = []
            for _ in 0..<30 {
                var began = PressBenchmark.now()
                _ = TextRules(vocabulary: vocabulary, reach: [])
                    .dictionary(for: english, expandsSnippets: true)
                made.append(PressBenchmark.now() - began)
                began = PressBenchmark.now()
                kept = TextRules(vocabulary: vocabulary, reach: [])
                    .lineDictionary(locale: english, screen: ScreenWords(), reusing: kept)
                reused.append(PressBenchmark.now() - began)
            }
            PressBenchmark.report("dictionary, \(count) words: made at each press", made)
            PressBenchmark.report(
                "dictionary, \(count) words: kept while unchanged", Array(reused.dropFirst()))
        }
    }

    @Test func aPressAsksForTheMicrophone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-press-order-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundle = try PressContextBenchmark.buildStandIn(in: directory)

        NSApplication.shared.setActivationPolicy(.accessory)
        let panel = PreviewPanel(model: PreviewModel())
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        let capture = StampedCapture()
        let key = PostedHotkey(hotkey: HotkeyTakeTests.hotkey)
        let way = Way()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = capture
        parts.recognizer = FakeRecognizer(takes: Array(repeating: "hello there", count: 200))
        parts.otherAudio = FakeOtherAudio(playing: nil)
        parts.pasteboard = QuietPasteboard()
        parts.rawShortcutHeld = { false }
        parts.hotkey = { _, _ in key }
        parts.pressGivesWay = { way.gives }
        let coordinator = TakeCoordinator(
            preview: PreviewModel(), history: HistoryModel(), vocabulary: VocabularyModel(),
            settings: Settings(
                hotkey: HotkeyTakeTests.hotkey, locale: Locale(identifier: "en_US"),
                saveAudio: false, learnFromFixes: false), parts: parts)
        coordinator.startHotkey()
        defer { coordinator.stopHotkey() }

        for (name, chars, busy) in [
            ("idle app", 1_000, 0), ("4M characters", 4_000_000, 0),
            ("app busy in 100 ms pieces", 1_000, 100), ("app busy in 180 ms pieces", 1_000, 180),
            ("app hung", 1_000, 60_000),
        ] {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.createsNewApplicationInstance = true
            configuration.arguments = ["--chars", "\(chars)", "--busy", "\(busy)"]
            let front = try await NSWorkspace.shared.openApplication(
                at: bundle, configuration: configuration)
            let opened = PressBenchmark.now()
            defer { front.forceTerminate() }
            var ready = false
            while !ready, PressBenchmark.now() - opened < 10_000_000_000 {
                ready =
                    AccessibilityStart.lookUpFocusedPID() == front.processIdentifier
                    && PressContextBenchmark.characters() >= chars
                if !ready {
                    front.activate()
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            if !ready {
                print(
                    "BENCH \(name): trusted \(AXIsProcessTrusted()), ended \(front.isTerminated), active \(front.isActive), front is it \(NSWorkspace.shared.frontmostApplication == front), focused is it \(AccessibilityStart.lookUpFocusedPID() == front.processIdentifier), characters \(PressContextBenchmark.characters())"
                )
            }
            print("BENCH \(name): stand-in in front \(ready)")
            guard ready else { continue }
            while busy > 0, PressBenchmark.now() - opened < 6_000_000_000 { await Task.yield() }

            for gives in [false, true] {
                way.gives = gives
                var times: [UInt64] = []
                for round in 0..<8 {
                    capture.forget()
                    let at = Double(round) * 10
                    let began = PressBenchmark.now()
                    key.press(at: at)
                    #expect(await eventually { capture.askedAt != nil })
                    if let asked = capture.askedAt { times.append(asked - began) }
                    key.key(53, at: at + 1)
                    key.release(at: at + 2)
                    #expect(await eventually { !coordinator.hasTakeInFlight })
                }
                PressBenchmark.report(
                    "\(name): press to microphone asked, coordinator, \(gives ? "read after, as with the panel open" : "today")",
                    times)
            }
            await Self.microphoneFirst(name)
            if chars > 1_000_000 { Self.count() }
        }
    }

    static func microphoneFirst(_ name: String) async {
        let focus = AccessibilityFocusReader()
        let context = ContextCapture(focus: { focus.snapshot() })
        let capture = StampedCapture()
        var asked: [UInt64] = []
        for _ in 0..<8 {
            capture.forget()
            let began = PressBenchmark.now()
            let opening = Task.detached(priority: .userInitiated) {
                try? await capture.start(device: nil)
            }
            _ = context.snapshot(clipboardSince: nil)
            _ = await opening.value
            if let at = capture.askedAt { asked.append(at - began) }
            _ = await capture.stop()
        }
        PressBenchmark.report("\(name): microphone asked first, same read after", asked)
    }

    static func count() {
        guard let text = SystemAccessibility().focusedText().value else {
            print("BENCH no field text to count")
            return
        }
        let limit = ContextCapture.fieldTextLimit
        var whole: [UInt64] = []
        var bounded: [UInt64] = []
        for _ in 0..<10 {
            var began = PressBenchmark.now()
            let over = text.count >= limit
            whole.append(PressBenchmark.now() - began)
            began = PressBenchmark.now()
            let past = text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex) != nil
            bounded.append(PressBenchmark.now() - began)
            #expect(over == past)
        }
        PressBenchmark.report("field text of 4M characters: counted whole", whole)
        PressBenchmark.report("field text of 4M characters: counted to the limit", bounded)
    }
}
