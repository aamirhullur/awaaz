import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Privacy {
        static let storePath = AXQuery.containing("/store").with(role: "AXStaticText")

        @Test func factsArePresentAndPointAtTheThrowawayStore() async throws {
            try await withApp { app in
                try await app.show(.privacy)
                for fact in ["Network", "Data", "Encryption", "Your fixes", "Screen"] {
                    _ = try await app.element(AXQuery.role("AXStaticText", fact))
                }
                _ = try await app.element(
                    .containing(
                        "None. The app has no network entitlement and makes no connections."))
                let store = E2EMode.storeDirectory(in: app.root).path(percentEncoded: false)
                let shown =
                    (try await app.text(Self.storePath)
                    as NSString)
                    .expandingTildeInPath
                #expect(
                    URL(filePath: shown).standardizedFileURL.path(percentEncoded: false)
                        .trimmingSuffix("/") == store.trimmingSuffix("/"),
                    "the Data fact names the throwaway store")
                #expect(!shown.contains("Application Support"))
                _ = try await app.element(.containing("with a key in a throwaway file"))
            }
        }

        // ADR 0013 D182
        @Test func exportEverythingWritesTheArchive() async throws {
            try await withApp(arguments: { root in
                [E2EMode.exportFlag, root.appending(path: "export").path(percentEncoded: false)]
            }) { app in
                try await app.show(.privacy)
                let folder = app.root.appending(path: "export", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true)
                try await app.press(.id("privacy.exportAll"))
                let target = try await Wait.value("the export folder", timeout: .seconds(10)) {
                    try FileManager.default.contentsOfDirectory(
                        at: folder, includingPropertiesForKeys: nil
                    ).first { $0.lastPathComponent.hasSuffix("-awaaz-export") }
                }
                try await Wait.until("the export files") {
                    let names = Set(
                        try FileManager.default.contentsOfDirectory(
                            atPath: target.path(percentEncoded: false)))
                    return names.isSuperset(of: [
                        "takes.json", "dictionary.json", "fixes.json", "meetings.json",
                        "\(E2EFixture.audioTakeID.uuidString).m4a",
                    ])
                }
                let takes =
                    try JSONSerialization.jsonObject(
                        with: Data(contentsOf: target.appending(path: "takes.json"))) as? [Any]
                #expect(takes?.count == app.fixture.takes.count)
                let meetings =
                    try JSONSerialization.jsonObject(
                        with: Data(contentsOf: target.appending(path: "meetings.json"))) as? [Any]
                #expect(meetings?.count == app.fixture.meetings.count)
                let dictionary =
                    try JSONSerialization.jsonObject(
                        with: Data(contentsOf: target.appending(path: "dictionary.json")))
                    as? [String: Any]
                #expect((dictionary?["snippets"] as? [Any])?.count == E2EFixture.snippets.count)
                let audio = try Data(
                    contentsOf: target.appending(path: "\(E2EFixture.audioTakeID.uuidString).m4a"))
                #expect(audio.count > 100)
            }
        }

        @Test func cancellingDeleteEverythingKeepsTheTakes() async throws {
            try await withApp { app in
                try await app.show(.privacy)
                try await app.press(.id("privacy.deleteAll"))
                try await app.cancelSheet("privacy.deleteAll.sheet")
                #expect(try await app.element(.id("privacy.deleteAll")).isEnabled == true)
                try await app.show(.today)
                #expect(app.elements(.id("today.take")).count == app.fixture.todayTakes.count)
            }
        }

        @Test func deleteEverythingAsksThenEmptiesTheThrowawayStore() async throws {
            try await withApp { app in
                try await app.show(.privacy)
                try await app.press(.id("privacy.deleteAll"))
                try await E2E.Dictionary.confirm(app, "privacy.deleteAll.sheet")
                try await Wait.until("Delete All to turn off") {
                    app.mainWindowNow?.first(.id("privacy.deleteAll"))?.isEnabled == false
                }
                #expect(try await app.element(.id("privacy.exportAll")).isEnabled == false)
                try await app.sidebarRow(.today).setSelected()
                _ = try await app.element(
                    AXQuery.id("today.headline").with(text: .exact("Nothing said yet today")))
                #expect(app.elements(.id("today.take")).isEmpty)
                #expect(
                    !app.elements(.id("sidebar.today")).contains {
                        $0.value?.contains("did not land") == true
                    })
                let takes = E2EMode.storeDirectory(in: app.root).appending(path: "takes")
                try await Wait.until("the sealed audio to go") {
                    let left = try FileManager.default.contentsOfDirectory(
                        atPath: takes.path(percentEncoded: false))
                    return left.isEmpty
                }
            }
        }
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
