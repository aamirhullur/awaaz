import AwaazCore
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazWriter
@testable import AwaazWriting

// ADR 0020 D10
@Suite struct LlamaEngineTests {
    enum WrongFile: String, CaseIterable {
        case missing, empty, text, cutShort, folder, noModelInside

        func make(in folder: URL) throws -> URL {
            let file = folder.appending(path: "\(rawValue).gguf")
            let header = Data("GGUF".utf8) + Data([3, 0, 0, 0])
            switch self {
            case .missing: break
            case .empty: try Data().write(to: file)
            case .text: try Data("this is a shopping list, not a model".utf8).write(to: file)
            case .cutShort: try header.write(to: file)
            case .folder:
                try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            case .noModelInside: try (header + Data(count: 16)).write(to: file)
            }
            return file
        }
    }

    @Test(
        "a wrong file is an error from the real framework, not a crash",
        arguments: WrongFile.allCases)
    func wrongFile(_ wrong: WrongFile) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try wrong.make(in: folder)
        #expect(throws: WriterModelError.notLoaded) { _ = try LlamaEngine(file: file) }

        let writer = GuardedWriter(ModelWriter(WriterModel { file }), clock: TestClock())
        let said = "the blorp plan ships Thursday"
        let write = await writer.write(WriteRequest(shaped: said, context: TakeContext()))
        #expect(write == GuardedWrite(text: said, fallback: .failed("notLoaded")))
    }
}
