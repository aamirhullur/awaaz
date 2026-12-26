import AwaazCore
import AwaazHotkey
import AwaazStore
import AwaazTestSupport
import Darwin
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D143
extension LandingTakeTests {
    // ADR 0011 D143
    struct HeldSave {
        let path: String

        init(replacingAudioIn folder: URL, besides others: [HeldSave] = []) throws {
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "m4a" }.map { $0.path(percentEncoded: false) }
            path = try #require(files.first { file in !others.contains { $0.path == file } })
            try FileManager.default.removeItem(atPath: path)
            try #require(mkfifo(path, 0o600) == 0)
        }

        func release() -> Bool {
            let descriptor = open(path, O_WRONLY | O_NONBLOCK)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }

    private static let listed = 230

    private func withOverlap(
        _ body: (Rig, HeldSave, _ hold: (Bool) async throws -> HeldSave?) async throws -> Void
    ) async throws {
        try await withRig(settings: Self.savesAudio) { rig in
            for index in 0..<Self.listed {
                try rig.store.save(
                    TakeRecord(
                        startedAt: AppClock.now.addingTimeInterval(-Double(index + 1) * 3600),
                        durationMs: 2000, rawText: "take \(index)", finalText: "take \(index)",
                        mode: .dictate, receipt: Receipt(text: "take \(index)")),
                    audioData: nil)
            }
            rig.history.store = rig.store
            rig.history.loadOlder()
            #expect(rig.history.rows.count == Self.listed)
            let scratch = StoreOpener.scratchDirectory(in: rig.store.directory)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let older = try #require(try await say(rig) { try HeldSave(replacingAudioIn: scratch) })
            defer { _ = older.release() }
            #expect(await eventually { rig.coordinator.takePhases == ["storing"] })
            #expect(rig.preview.phase == .carrying)
            try await body(rig, older) { holds in
                try await say(rig) {
                    holds ? try HeldSave(replacingAudioIn: scratch, besides: [older]) : nil
                }
            }
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
        }
    }

    private func say(
        _ rig: Rig, whileHeard: () throws -> HeldSave?
    ) async throws -> HeldSave? {
        let fed = rig.recognizer.fed
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
        let held = try whileHeard()
        rig.coordinator.hotkeyEvent(.up)
        return held
    }

    private func expectWhole(_ rig: Rig, _ step: String) {
        let whole = HistoryModel(center: NotificationCenter())
        whole.store = rig.store
        whole.loadOlder()
        #expect(rig.history.rows == whole.rows, "\(step)")
        #expect(rig.history.filteredRows == whole.filteredRows, "\(step)")
        #expect(rig.history.sections == whole.sections, "\(step)")
        #expect(rig.history.outcomes == whole.outcomes, "\(step)")
        #expect(rig.history.todayStats == whole.todayStats, "\(step)")
        #expect(rig.history.weekStats == whole.weekStats, "\(step)")
        #expect(rig.history.hasOlder == whole.hasOlder, "\(step)")
        #expect(rig.history.error == nil, "\(step)")
    }

    private func expectShortRead(_ rig: Rig, _ step: () async throws -> Void) async throws {
        let oldest = try #require(rig.history.rows.last)
        try rig.store.update(id: oldest.id, finalText: "changed with no word to the history")
        try await step()
        #expect(rig.history.rows.last == oldest, "the whole list was read")
        try rig.store.update(id: oldest.id, finalText: oldest.finalText)
    }

    @Test func aReceiptBeforeTheOlderTakeIsStoredShows() async throws {
        try await withOverlap { rig, older, sayNewer in
            rig.focus.now = FakeFocus.field
            try await expectShortRead(rig) {
                _ = try await sayNewer(false)
                #expect(await eventually { rig.history.rows.count == Self.listed + 1 })
            }
            #expect(rig.pastes.strokes == 1)
            #expect(rig.history.rows.first?.didNotLand == false)
            expectWhole(rig, "the newer take is stored")

            #expect(await eventually { older.release() })
            #expect(await eventually { rig.history.rows.count == Self.listed + 2 })
            #expect(rig.history.rows[1].finalText == "hello there")
            #expect(!rig.history.rows[1].didNotLand)
            expectWhole(rig, "the older take is stored")
        }
    }

    @Test func aReceiptAfterTheOlderTakeIsStoredShows() async throws {
        try await withOverlap { rig, older, sayNewer in
            try await expectShortRead(rig) {
                _ = try await sayNewer(false)
                #expect(await eventually { rig.history.rows.count == Self.listed + 1 })
            }
            #expect(rig.history.rows.first?.didNotLand == true)
            expectWhole(rig, "the newer take is stored")

            #expect(await eventually { older.release() })
            #expect(await eventually { rig.history.rows.count == Self.listed + 2 })
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(rig.history.rows[1].didNotLand)
            expectWhole(rig, "the older take is stored")

            rig.focus.now = FakeFocus.field
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(await eventually { !rig.history.rows[1].didNotLand })
            #expect(!rig.history.rows[0].didNotLand)
            expectWhole(rig, "both takes are dropped")
        }
    }

    @Test func aReceiptOnAnOlderTakeAlreadyListedShows() async throws {
        try await withOverlap { rig, older, sayNewer in
            rig.focus.now = FakeFocus.field
            let newer = try #require(try await sayNewer(true))
            defer { _ = newer.release() }
            #expect(await eventually { rig.coordinator.takePhases == ["storing", "storing"] })
            #expect(rig.pastes.strokes == 1)
            #expect(rig.history.rows.count == Self.listed)

            // ADR 0011 D143
            for (count, save) in [(1, newer), (2, older)] {
                var tries = 0
                while !save.release(), tries < 1_000_000 { tries += 1 }
                while try rig.store.countTakes(since: .distantPast) < Self.listed + count,
                    tries < 1_000_000
                { tries += 1 }
            }
            #expect(rig.history.rows.count == Self.listed)

            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(rig.history.rows.count == Self.listed + 2)
            #expect(rig.history.rows[1].finalText == "hello there")
            #expect(!rig.history.rows[1].didNotLand)
            expectWhole(rig, "both takes are stored")
        }
    }
}
