import AwaazCore
import AwaazHotkey
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D143
extension LandingTakeTests {
    // ADR 0011 D143
    @MainActor
    final class HeldSaves {
        enum Point { case beforeSaving, afterSaving }

        private var next: Point?
        private var waiter: CheckedContinuation<Void, Never>?

        var isHolding: Bool { waiter != nil }

        func holdNext(_ point: Point) {
            next = point
        }

        func release() {
            next = nil
            waiter?.resume()
            waiter = nil
        }

        func save(_ record: TakeRecord, audio: URL?, to store: TakeStore) async throws {
            let point = next
            next = nil
            if point == .beforeSaving { await hold() }
            try await store.onQueue { store in try store.save(record, audio: audio) }
            if point == .afterSaving { await hold() }
        }

        private func hold() async {
            await withCheckedContinuation { waiter = $0 }
        }
    }

    private static let listed = 230

    private func withOverlap(
        holdingOlder point: HeldSaves.Point, _ body: (Rig, HeldSaves) async throws -> Void
    ) async throws {
        let saves = HeldSaves()
        try await withRig(saves: saves) { rig in
            defer { saves.release() }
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
            saves.holdNext(point)
            await say(rig)
            #expect(await eventually { saves.isHolding })
            #expect(rig.coordinator.takePhases == ["storing"])
            #expect(rig.preview.phase == .carrying)
            #expect(rig.history.rows.count == Self.listed)
            try await body(rig, saves)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
        }
    }

    private func say(_ rig: Rig) async {
        let fed = rig.recognizer.fed
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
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
        try await withOverlap(holdingOlder: .beforeSaving) { rig, saves in
            rig.focus.now = FakeFocus.field
            try await expectShortRead(rig) {
                await say(rig)
                #expect(await eventually { rig.history.rows.count == Self.listed + 1 })
            }
            #expect(rig.pastes.strokes == 1)
            #expect(rig.history.rows.first?.didNotLand == false)
            expectWhole(rig, "the newer take is stored")

            saves.release()
            #expect(await eventually { rig.history.rows.count == Self.listed + 2 })
            #expect(rig.history.rows[1].finalText == "hello there")
            #expect(!rig.history.rows[1].didNotLand)
            expectWhole(rig, "the older take is stored")
        }
    }

    @Test func aReceiptAfterTheOlderTakeIsStoredShows() async throws {
        try await withOverlap(holdingOlder: .beforeSaving) { rig, saves in
            try await expectShortRead(rig) {
                await say(rig)
                #expect(await eventually { rig.history.rows.count == Self.listed + 1 })
            }
            #expect(rig.history.rows.first?.didNotLand == true)
            expectWhole(rig, "the newer take is stored")

            saves.release()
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
        try await withOverlap(holdingOlder: .afterSaving) { rig, saves in
            rig.focus.now = FakeFocus.field
            try await expectShortRead(rig) {
                await say(rig)
                #expect(await eventually { rig.history.rows.count == Self.listed + 2 })
            }
            #expect(rig.pastes.strokes == 1)
            #expect(rig.history.rows[1].finalText == "hello there")
            #expect(rig.history.rows[1].didNotLand)
            expectWhole(rig, "the newer take is stored and lists the older one")

            saves.release()
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(!rig.history.rows[1].didNotLand)
            expectWhole(rig, "the older take's receipt is stored")
        }
    }
}
