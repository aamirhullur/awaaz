import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct ProfileStoreTests {
    @Test func savesListsUpdatesAndDeletesProfiles() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            #expect(try store.profiles().isEmpty)
            try store.saveProfile(.terminal)
            try store.saveProfile(.chat)
            #expect(try store.profiles() == [.chat, .terminal])

            var quieter = AppProfile.chat
            quieter.tone = .plain
            quieter.prompt = "Short answers."
            try store.saveProfile(quieter)
            #expect(try store.profiles() == [quieter, .terminal])

            try store.deleteProfile(id: "terminal")
            try store.deleteProfile(id: "never there")
            #expect(try store.profiles() == [quieter])
        }
    }
}
