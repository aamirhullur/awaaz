import AwaazParakeet
import Foundation

// ADR 0013 D452
actor ListenProbeFile: ListenSink {
    private let folder: URL
    private let words: FileHandle
    private let vectors: FileHandle
    private var windows: [String: Int] = [:]
    private var rows = 0
    private var dimension: Int?
    private var frameSeconds: Double?
    private(set) var failure: (any Error)?

    init(folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let wordsFile = folder.appending(path: "words.jsonl")
        let vectorsFile = folder.appending(path: "vectors.f16")
        for file in [wordsFile, vectorsFile] {
            guard
                FileManager.default.createFile(
                    atPath: file.path(percentEncoded: false), contents: nil)
            else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
        }
        self.folder = folder
        self.words = try FileHandle(forWritingTo: wordsFile)
        self.vectors = try FileHandle(forWritingTo: vectorsFile)
    }

    func heard(_ window: ListenWindow, clip: String, from start: Double) {
        let index = windows[clip, default: 0]
        windows[clip] = index + 1
        guard failure == nil else { return }
        do {
            if let dimension, dimension != window.dimension {
                throw CocoaError(.coderInvalidValue)
            }
            dimension = window.dimension
            frameSeconds = window.frameSeconds
            var lines = Data()
            var halves: [Float16] = []
            halves.reserveCapacity(window.words.count * window.dimension * 2)
            for word in window.words {
                let line: [String: Any?] = [
                    "clip": clip, "window": index, "from": start, "row": rows, "text": word.text,
                    "first_frame": word.firstFrame, "last_frame": word.lastFrame,
                    "confidence": Double(word.confidence),
                    "entropy": word.entropy.map { Double($0) },
                    "energy": Double(word.energy), "gap_energy": word.gapEnergy.map { Double($0) },
                    "gap_frames": word.gapFrames,
                ]
                lines += try JSONSerialization.data(
                    withJSONObject: line.mapValues { $0 ?? NSNull() }, options: [.sortedKeys])
                lines += Data("\n".utf8)
                halves += word.vector.map { Float16($0) }
                halves += word.gapVector.map { Float16($0) }
                rows += 1
            }
            try words.write(contentsOf: lines)
            try halves.withUnsafeBytes { try vectors.write(contentsOf: $0) }
        } catch {
            failure = error
        }
    }

    func finish() throws {
        try words.close()
        try vectors.close()
        if let failure { throw failure }
        let meta: [String: Any] = [
            "dimension": dimension ?? 0, "frame_seconds": frameSeconds ?? 0, "words": rows,
            "clips": windows.count, "windows": windows.values.reduce(0, +),
            "row": "encoder mean over the word, then over its gap, float16 little-endian",
        ]
        try JSONSerialization.data(withJSONObject: meta, options: [.sortedKeys, .prettyPrinted])
            .write(to: folder.appending(path: "meta.json"))
    }
}
