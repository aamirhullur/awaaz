import AwaazCore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazCuts

final class Loads: Sendable {
    private let count = Mutex(0)
    private let gate: DispatchSemaphore?
    private let fails: Bool

    init(gate: DispatchSemaphore? = nil, fails: Bool = false) {
        self.gate = gate
        self.fails = fails
    }

    var all: Int { count.withLock { $0 } }

    func load() throws -> WordTagger {
        count.withLock { $0 += 1 }
        if let gate { _ = gate.waitForRealWork() }
        if fails { throw FakeFailure() }
        return try Fixture.tagger { ids in ids.map { _ in 0 } }
    }
}

// ADR 0019 D13
@Suite struct CutTaggerLifetimeTests {
    private let heard = ShapedText(heard: "We should, we need to finish the report.")
    private let folder = URL(filePath: "/")

    @Test func prepareLoadsTheModelOnceForTheTakesThatFollow() async {
        let loads = Loads()
        let tagger = CutTagger(locate: { [folder] in folder }) { _ in try loads.load() }
        await tagger.prepare()
        await tagger.prepare()
        #expect(await tagger.cut(heard, by: .now + .seconds(60)).fallback == nil)
        #expect(await tagger.cut(heard, by: .now + .seconds(60)).fallback == nil)
        #expect(loads.all == 1)
    }

    @Test func prepareWithNoModelInstalledLoadsNothing() async {
        let loads = Loads()
        let tagger = CutTagger(locate: { nil }) { _ in try loads.load() }
        await tagger.prepare()
        #expect(
            await tagger.cut(heard, by: .now + .seconds(60)) == .unchanged(heard, .notInstalled))
        #expect(loads.all == 0)
    }

    @Test func anIdleModelUnloadsAfterFiveMinutes() async {
        let clock = TestClock()
        let loads = Loads()
        let tagger = CutTagger(locate: { [folder] in folder }, clock: clock) { _ in
            try loads.load()
        }
        #expect(await tagger.cut(heard, by: .now + .seconds(60)).fallback == nil)
        await clock.advance(by: .seconds(299))
        await tagger.prepare()
        #expect(loads.all == 1)
        await clock.advance(by: .seconds(300))
        #expect(
            await eventually {
                await tagger.prepare()
                return loads.all == 2
            })
    }

    @Test func aModelThatFailedToLoadIsTriedAgainOnlyAfterTheIdleLimit() async {
        let clock = TestClock()
        let loads = Loads(fails: true)
        let tagger = CutTagger(locate: { [folder] in folder }, clock: clock) { _ in
            try loads.load()
        }
        #expect(await tagger.cut(heard, by: .now + .seconds(60)) == .unchanged(heard, .loadFailed))
        #expect(await tagger.cut(heard, by: .now + .seconds(60)) == .unchanged(heard, .loadFailed))
        #expect(loads.all == 1)
        await clock.advance(by: .seconds(300))
        #expect(
            await eventually {
                _ = await tagger.cut(heard, by: .now + .seconds(60))
                return loads.all == 2
            })
    }
}

// ADR 0019 D14
@Suite struct CutTaggerLoadDeadlineTests {
    private let heard = ShapedText(heard: "We should, we need to finish the report.")

    @Test func aModelStillLoadingAtTheDeadlineKeepsTheText() async {
        let gate = DispatchSemaphore(value: 0)
        let loads = Loads(gate: gate)
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in try loads.load() }
        let answer = await tagger.cut(heard, by: .now + .milliseconds(50))
        #expect(answer == .unchanged(heard, .deadline))
        gate.signal()
        #expect(await tagger.cut(heard, by: .now + .seconds(60)).fallback == nil)
        #expect(loads.all == 1)
    }
}
