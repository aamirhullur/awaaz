import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

@Suite struct VariableLimitCheck {
    @Test func mainsQueriesOnEachSideOfTheLimit() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        for count in [32_766, 32_767, 99_999, 100_000] {
            let ids = (0..<count).map { _ in UUID() }
            var said = "accepted"
            do { _ = try store.fixOutcomes(takes: ids) } catch {
                said = "refused: " + "\(error)".prefix(50)
            }
            print("BENCH main's fixOutcomes with \(count) ids: \(said)")
            #expect((said == "accepted") == (count < 100_000))
        }
    }
}
