import Testing

@testable import Awaaz

@Suite struct SettingsTabTests {
    @Test func theTabsReadInOrder() {
        #expect(
            SettingsTab.allCases.map(\.title) == [
                "General", "Keys", "Microphone", "Models", "Dictionary", "Meetings", "History",
            ])
    }
}
