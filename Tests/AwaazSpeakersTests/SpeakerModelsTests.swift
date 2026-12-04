import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D9
@Suite struct SpeakerModelsTests {
    private func app(withModels: Bool) throws -> (bundle: Bundle, root: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let app = root.appending(path: "Speakers.app")
        let contents = app.appending(path: "Contents")
        let resources = contents.appending(path: "Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "test.speakers", "CFBundlePackageType": "APPL",
        ]
        let plist = try PropertyListSerialization.data(
            fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appending(path: "Info.plist"))
        if withModels {
            try FileManager.default.createDirectory(
                at: resources.appending(path: "Models/speaker-diarization"),
                withIntermediateDirectories: true)
        }
        return (try #require(Bundle(url: app)), root)
    }

    @Test func theBundledModelsAreFoundInResourcesModels() throws {
        let (bundle, root) = try app(withModels: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let found = try #require(SpeakerModels.bundled(in: bundle))
        #expect(found.lastPathComponent == "speaker-diarization")
        #expect(found.deletingLastPathComponent().lastPathComponent == "Models")
    }

    @Test func aBuildWithoutTheModelsHasNone() throws {
        let (bundle, root) = try app(withModels: false)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(SpeakerModels.bundled(in: bundle) == nil)
    }

    @Test func aFolderWithoutTheModelsFailsToLoad() async throws {
        let empty = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        await #expect(throws: OfflineDiarizationError.self) {
            _ = try await SpeakerModels.load(from: empty)
        }
    }
}
