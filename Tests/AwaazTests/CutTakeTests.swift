import AwaazCore
import AwaazCuts
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Foundation
import Synchronization
import Testing

@testable import Awaaz

nonisolated final class FakeCutter: WordCutting {
    private let words: Set<Int>
    private let calls = Mutex<[String]>([])
    let isInstalled: Bool

    init(cutting words: Set<Int>, installed: Bool = true) {
        self.words = words
        isInstalled = installed
    }

    var seen: [String] { calls.withLock { $0 } }

    func prepare() async {
        calls.withLock { $0.append("prepare") }
    }

    func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText {
        calls.withLock { $0.append("cut \(text.text)") }
        return .cut(text.cutting(words: words))
    }
}

// ADR 0019 D12
@Suite struct CutTakeTests {
    static let correction = "Let's meet on Thursday, no wait, on Friday"

    struct Take {
        let record: TakeRecord?
        let pasted: [String]
    }

    private func take(
        hearing heard: String, cutter: (any WordCutting)?, locale: String = "en_US"
    ) async throws -> Take {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-cut-take-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        let taken: Take
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let pastes = PasteLog()
            let recognizer = FakeRecognizer(takes: [heard])
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.capture = FakeCapture()
            parts.recognizer = recognizer
            parts.otherAudio = FakeOtherAudio(audible: false)
            parts.focus = FakeFocus()
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            parts.cutter = cutter
            let coordinator = TakeCoordinator(
                preview: PreviewModel(), history: HistoryModel(),
                vocabulary: VocabularyModel(),
                settings: Settings(
                    mutesOtherAudio: false, locale: Locale(identifier: locale), saveAudio: false,
                    learnFromFixes: false, usesScreenWords: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            let (stored, storing) = AsyncStream.makeStream(of: UUID.self)
            coordinator.stored = { storing.yield($0) }
            var storedTakes = stored.makeAsyncIterator()
            coordinator.hotkeyEvent(.down)
            await recognizer.waitUntilFed(10)
            coordinator.hotkeyEvent(.up)
            let first = await storedTakes.next(isolation: #isolation)
            let id = try #require(first)
            #expect(!coordinator.hasTakeInFlight)
            taken = Take(record: try store.take(id: id), pasted: pastes.texts)
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
        return taken
    }

    @Test func aCorrectionIsCutBeforeThePaste() async throws {
        let cutter = FakeCutter(cutting: [2, 3, 4, 5])
        let taken = try await take(hearing: Self.correction, cutter: cutter)
        #expect(taken.pasted == ["Let's meet on Friday "])
        #expect(taken.record?.finalText == "Let's meet on Friday")
        #expect(taken.record?.rawText == Self.correction)
        #expect(cutter.seen == ["prepare", "cut \(Self.correction)"])
    }

    @Test func withoutACutterTheTakePastesWhatItDoesToday() async throws {
        let taken = try await take(hearing: Self.correction, cutter: nil)
        #expect(taken.pasted == [Self.correction + " "])
        #expect(taken.record?.finalText == Self.correction)
    }

    @Test func withNoModelInstalledTheTakePastesWhatItDoesToday() async throws {
        let taken = try await take(
            hearing: Self.correction, cutter: CutTagger(locate: { nil }))
        #expect(taken.pasted == [Self.correction + " "])
        #expect(taken.record?.finalText == Self.correction)
    }

    @Test func withNoModelInstalledTheTakeNeverReachesTheCutter() async throws {
        let cutter = FakeCutter(cutting: [2, 3, 4, 5], installed: false)
        let taken = try await take(hearing: Self.correction, cutter: cutter)
        #expect(taken.pasted == [Self.correction + " "])
        #expect(cutter.seen.isEmpty)
    }

    @Test func aTakeInAnotherLanguageNeverReachesTheCutter() async throws {
        let cutter = FakeCutter(cutting: [0])
        let heard = "wir sehen uns am Freitag"
        let taken = try await take(hearing: heard, cutter: cutter, locale: "de_DE")
        #expect(taken.pasted == [heard + " "])
        #expect(cutter.seen.isEmpty)
    }

    @Test func theCutKeepsWhereEveryWordCameFromThroughTheDictionary() {
        let heard = "Ask zed bar on Thursday, no wait, on Friday"
        let rules = TextRules(
            vocabulary: Vocabulary(
                replacements: [Replacement(spoken: "zed bar", written: "Zedbar")]),
            reach: [])
        let cut = Shaper.cleaned(heard, mode: .dictate, locale: Locale(identifier: "en_US"))
            .cutting(words: [3, 4, 5, 6])
        let shaped = rules.take(cleaned: cut, mode: .dictate, dictionary: nil)
        #expect(shaped.text == "Ask Zedbar on Friday")
        #expect(shaped.heard == heard)
        let repair = (shaped.text as NSString).range(of: "on Friday")
        #expect(
            shaped.heardRange(of: repair.location..<(repair.location + repair.length)) == 34..<43)
        #expect(Set([12..<14, 15..<24, 25..<27, 28..<33]).isSubset(of: shaped.removed))
    }
}
