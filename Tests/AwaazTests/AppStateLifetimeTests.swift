import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0013 D434
@MainActor @Suite struct AppStateLifetimeTests {
    let folder = URL(filePath: NSTemporaryDirectory()).appending(
        path: "al-\(UUID().uuidString.prefix(8))")

    func store() throws -> TakeStore {
        try TakeStore(directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
    }

    @Test func anAppsCoordinatorsPrunerAndStoreAreGoneOnceItIs() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let leftovers: Leftovers
        do {
            let store = try store()
            let app = AppState(
                offscreen: store, defaults: TestDefaults(),
                storeDirectory: folder.appending(path: "store"))
            leftovers = Leftovers(app, app.coordinator, app.meetings, app.pruner, store)
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    @Test func aStoredTakeStillReachesThePruner() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let leftovers: Leftovers
        do {
            let store = try store()
            let app = AppState(
                offscreen: store, defaults: TestDefaults(),
                storeDirectory: folder.appending(path: "store"))
            leftovers = Leftovers(app, app.coordinator, store)
            let id = UUID()
            app.coordinator.stored?(id)
            #expect(app.pruner.lastStored == id)
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    @Test func anAppWithItsOwnDoorIsStillKeptByIt() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let leftovers: Leftovers
        do {
            let app = AppState(
                offscreen: nil, defaults: TestDefaults(), storeDirectory: folder,
                remoteFolder: folder)
            leftovers = Leftovers(app, app.coordinator)
        }
        withKnownIssue("its remote door keeps the app; once fixed, wait in OtherAppsTests") {
            #expect(leftovers.gone)
        }
    }
}
