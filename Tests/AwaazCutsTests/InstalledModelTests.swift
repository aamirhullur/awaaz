import Foundation
import Testing

@testable import AwaazCuts

// ADR 0019 D10
@Suite struct InstalledModelTests {
    private let models = FileManager.default.temporaryDirectory
        .appending(path: "cuts-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func place(_ names: [String]) throws -> URL {
        let folder = models.appending(path: CutTagger.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names {
            try Data().write(to: folder.appending(path: name))
        }
        return folder
    }

    @Test func noFolderMeansNoModel() {
        #expect(CutTagger.installed(in: models) == nil)
    }

    @Test func aFolderMissingAFileIsNotAModel() throws {
        defer { try? FileManager.default.removeItem(at: models) }
        _ = try place(["Tagger.mlpackage", "runtime.json"])
        #expect(CutTagger.installed(in: models) == nil)
    }

    @Test func aFolderWithEveryFileIsTheModel() throws {
        defer { try? FileManager.default.removeItem(at: models) }
        let folder = try place(["Tagger.mlpackage", "tokenizer.json", "runtime.json"])
        #expect(CutTagger.installed(in: models) == folder)
    }
}
