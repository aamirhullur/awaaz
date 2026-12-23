import Foundation
import Testing

@testable import Awaaz
@testable import AwaazParakeet

// ADR 0013 D452
@Suite struct ListenProbeFileTests {
    private func word(_ text: String, _ value: Float) -> ListenWindow.Word {
        ListenWindow.Word(
            text: text, firstFrame: 1, lastFrame: 2, confidence: 0.5, entropy: nil, energy: -30,
            gapEnergy: nil, gapFrames: 0, vector: [value, value + 1], gapVector: [-value, 0.25])
    }

    @Test func writesOneLinePerWordAndOneVectorRowEach() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try ListenProbeFile(folder: folder)
        let first = ListenWindow(
            dimension: 2, frameSeconds: 0.08, words: [word("one", 1), word("two", 2)])
        let second = ListenWindow(dimension: 2, frameSeconds: 0.08, words: [word("three", 3)])
        await file.heard(first, clip: "clip-a", from: 0)
        await file.heard(second, clip: "clip-a", from: 12.5)
        try await file.finish()

        let lines = try String(contentsOf: folder.appending(path: "words.jsonl"), encoding: .utf8)
            .split(separator: "\n")
            .map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] ?? [:] }
        #expect(lines.map { $0["text"] as? String } == ["one", "two", "three"])
        #expect(lines.map { $0["row"] as? Int } == [0, 1, 2])
        #expect(lines.map { $0["window"] as? Int } == [0, 0, 1])
        #expect(lines[2]["from"] as? Double == 12.5)
        #expect(lines[0]["entropy"] is NSNull)

        let bytes = try Data(contentsOf: folder.appending(path: "vectors.f16"))
        let halves = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)) }
        #expect(halves.map { Float($0) } == [1, 2, -1, 0.25, 2, 3, -2, 0.25, 3, 4, -3, 0.25])

        let meta =
            try JSONSerialization.jsonObject(
                with: Data(contentsOf: folder.appending(path: "meta.json"))) as? [String: Any]
        #expect(meta?["dimension"] as? Int == 2)
        #expect(meta?["words"] as? Int == 3)
        #expect(meta?["windows"] as? Int == 2)
    }
}
