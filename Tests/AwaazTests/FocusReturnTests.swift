import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@Suite struct FocusReturnTests {
    let clock = TestClock()
    let activations = AppActivations()
    let budget: Duration = .milliseconds(600)

    @Test func anActivationRightAfterTheAskBringsTheAppBackWithoutWaiting() async {
        defer { clock.stop() }
        let front = await activations.bringToFront(
            42, within: budget, on: clock, isFront: { false },
            activate: {
                activations.activated(42)
                return true
            })
        #expect(front)
        #expect(clock.now.offset == .zero)
    }

    @Test func anActivationWhileWaitingBringsTheAppBack() async {
        defer { clock.stop() }
        let waiting = Task {
            await activations.bringToFront(
                42, within: budget, on: clock, isFront: { false }, activate: { true })
        }
        #expect(await eventually { clock.sleeping == 1 })
        activations.activated(7)
        activations.activated(42)
        #expect(await waiting.value)
        #expect(clock.now.offset == .zero)
    }

    @Test func anotherAppBecomingActiveDoesNotCount() async {
        defer { clock.stop() }
        let waiting = Task {
            await activations.bringToFront(
                42, within: budget, on: clock, isFront: { false }, activate: { true })
        }
        #expect(await eventually { clock.sleeping == 1 })
        activations.activated(7)
        await clock.advance(by: budget)
        #expect(await waiting.value == false)
    }

    @Test func noActivationWithinTheBudgetFailsAtTheBudget() async {
        defer { clock.stop() }
        let waiting = Task {
            await activations.bringToFront(
                42, within: budget, on: clock, isFront: { false }, activate: { true })
        }
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: budget)
        #expect(await waiting.value == false)
    }

    @Test func aRefusedActivationFailsAtOnce() async {
        defer { clock.stop() }
        let front = await activations.bringToFront(
            42, within: budget, on: clock, isFront: { false }, activate: { false })
        #expect(front == false)
        #expect(clock.sleeping == 0)
    }

    @Test func anAppAlreadyInFrontOnceAskedNeedsNoNote() async {
        defer { clock.stop() }
        let front = await activations.bringToFront(
            42, within: budget, on: clock, isFront: { true }, activate: { true })
        #expect(front)
        #expect(clock.sleeping == 0)
    }
}
