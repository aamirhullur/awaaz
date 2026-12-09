import AwaazCore
import CoreGraphics
import Testing

@testable import AwaazInsert

@Suite struct SystemKeyEventsTests {
    @Test(arguments: [KeyStroke.commandV, .delete])
    func everyKeyEventAwaazPostsCarriesItsTag(_ stroke: KeyStroke) throws {
        let events = try SystemKeyEvents.events(for: stroke, in: nil)
        #expect(events.map(\.type) == [.keyDown, .keyUp])
        for event in events {
            #expect(event.getIntegerValueField(.eventSourceUserData) == PersonKeys.awaazTag)
        }
    }
}
