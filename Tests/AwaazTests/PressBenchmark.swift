import AppKit
import AwaazAudio
import AwaazCore
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct PressBenchmark {
    static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

    static func report(_ name: String, _ times: [UInt64]) {
        let sorted = times.sorted()
        let ms = { (time: UInt64) in String(format: "%.3f ms", Double(time) / 1e6) }
        print(
            "BENCH \(name): median \(ms(sorted[sorted.count / 2])) worst \(ms(sorted[sorted.count - 1])) first \(ms(times[0])) n \(times.count)"
        )
    }

    static func word(_ index: Int) -> String {
        let parts = ["bra", "ke", "lo", "mi", "ta", "vu", "zen", "dor", "fi", "gam"]
        var value = index
        var made = ""
        for _ in 0..<4 {
            made += parts[value % 10]
            value /= 10
        }
        return made.capitalized
    }

    @Test func theDictionaryIsMadeAtEveryPress() {
        for count in [0, 50, 300, 2000] {
            let vocabulary = Vocabulary(
                words: (0..<count).map(Self.word),
                replacements: (0..<count / 2).map {
                    Replacement(spoken: "\(Self.word($0)) said", written: Self.word($0 + 5000))
                })
            var times: [UInt64] = []
            for _ in 0..<30 {
                let began = Self.now()
                _ = TextRules(vocabulary: vocabulary, reach: [])
                    .dictionary(for: Locale(identifier: "en_US"), expandsSnippets: true)
                times.append(Self.now() - began)
            }
            Self.report("dictionary at a press, \(count) words", times)
        }
    }

    @Test func aPressHoldsTheMainThread() async throws {
        try await HotkeyTakeTests().withRig { rig in
            var held: [UInt64] = []
            var shown: [UInt64] = []
            for round in 0..<20 {
                let at = Double(round) * 10
                let began = Self.now()
                rig.key.press(at: at)
                while !rig.coordinator.hasTakeInFlight { await Task.yield() }
                held.append(Self.now() - began)
                while rig.preview.deviceName.isEmpty, Self.now() - began < 500_000_000 {
                    await Task.yield()
                }
                shown.append(Self.now() - began)
                rig.key.key(53, at: at + 1)
                rig.key.release(at: at + 2)
                #expect(await eventually { rig.isAtRest })
                rig.preview.deviceName = ""
            }
            Self.report("press to a take in flight, on fakes", held)
            Self.report("press to the microphone named, on fakes and the real list", shown)
        }
    }

    @Test func thePillShows() async {
        let model = PreviewModel()
        let panel = PreviewPanel(model: model)
        defer { panel.orderOut(nil) }
        panel.fixedFrame = CGRect(
            origin: CGPoint(x: -30_000, y: -30_000), size: panel.frame.size)
        var pressed: [UInt64] = []
        var drawn: [UInt64] = []
        for _ in 0..<10 {
            let began = Self.now()
            model.phase = .armed
            while !model.isShown { await Task.yield() }
            let due = Self.now()
            while !panel.isVisible { await Task.yield() }
            pressed.append(Self.now() - began)
            drawn.append(Self.now() - due)
            model.phase = .idle
            #expect(await eventually { !panel.isVisible })
        }
        Self.report("press to pill on screen, its 150 ms delay in", pressed)
        Self.report("pill due to pill on screen", drawn)
    }
}
