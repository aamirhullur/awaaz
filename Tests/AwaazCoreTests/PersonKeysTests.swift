import AwaazCore
import Synchronization
import Testing

@Suite struct PersonKeysTests {
    @Test func awaazsTaggedKeysNeverCountAndEveryOtherKeyDoes() {
        let keys = PersonKeys()
        #expect(!keys.keyDown(userData: PersonKeys.awaazTag, at: 10))
        #expect(keys.downs == 0)
        #expect(keys.lastDown == -.infinity)
        #expect(keys.keyDown(userData: 0, at: 11))
        #expect(keys.keyDown(userData: 7, at: 12))
        #expect(keys.downs == 2)
        #expect(keys.lastDown == 12)
    }

    @Test func aKeySeenLateNeverMovesTheLastKeyBack() {
        let keys = PersonKeys()
        keys.keyDown(userData: 0, at: 12)
        keys.keyDown(userData: 0, at: 11)
        #expect(keys.lastDown == 12)
        #expect(keys.downs == 2)
    }

    @Test func theTapHearsOnlyWhenTheWatchChanges() {
        let keys = PersonKeys()
        let heard = Mutex<[Bool]>([])
        keys.onWatchChange { [keys] in heard.withLock { $0.append(keys.isWatched) } }
        keys.watch(true)
        keys.watch(true)
        keys.watch(false)
        keys.watch(false)
        #expect(heard.withLock { $0 } == [true, false])
    }
}
