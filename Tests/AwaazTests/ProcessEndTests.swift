import Foundation
import Testing

// ADR 0012 D74
@Suite(.scan) nonisolated struct ProcessEndTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "Awaaz/App/Quit.swift": (
            2,
            "Quit.end, after the store is closed, and Quit.cutOff, which runs no exit handlers"
        ),
        "AwaazCommand/main.swift": (
            1, "the awaaz command, a process of its own that never opens the store"
        ),
        "AwaazRelaunch/main.swift": (
            1, "the relaunch helper, a process of its own that never opens the store"
        ),
    ]

    @Test func everyStoreIsOpenedWhereQuitClosesIt() throws {
        let found = try SourceScan.count(SourceScan.regex(#"StoreOpener\.open\("#))
        #expect(found == ["Awaaz/App/AppState.swift": 1, "Awaaz/App/HeadlessStore.swift": 1])
    }
}
