import Foundation
import Testing

// ADR 0016 D2
@Suite struct NoAudioFileTests {
    static let sources = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Sources/AwaazSpeakers")

    static let writes = [
        ".write(", "write(to:", "forWriting", "createFile(", "OutputStream", "AVAudioFile",
        "ExtAudioFile", "AudioFileCreate", "fopen(", "open(", "copyItem", "moveItem",
        "createDirectory", "removeItem", "temporaryDirectory", "NSTemporaryDirectory", "mkstemp",
        "tmpfile", "FileHandle",
    ]

    @Test func theSpeakerModuleWritesNoFile() throws {
        let files = try #require(
            FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        var scanned = 0
        var found: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            scanned += 1
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (number, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//") else { continue }
                for write in Self.writes where code.contains(write) {
                    found.append("\(file.lastPathComponent):\(number + 1) \(write)")
                }
            }
        }
        #expect(scanned > 10)
        #expect(found == [])
    }
}
