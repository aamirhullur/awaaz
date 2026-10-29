import Testing

@testable import AwaazStore

@Suite struct InMemoryKeyCustodyTests {
    @Test func returnsTheSameKeyEveryTime() throws {
        let custody = InMemoryKeyCustody()
        #expect(try custody.loadOrCreate() == custody.loadOrCreate())
    }

    @Test func returnsTheKeyItWasGiven() throws {
        let key = DataKey.random()
        #expect(try InMemoryKeyCustody(key: key).loadOrCreate() == key)
    }
}
