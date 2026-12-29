import AVFoundation
@testable import AwaazParakeet
import Darwin
import Foundation

/// The whole-take engine the app runs when a take ends, on a 16 kHz mono file.
func transcribe(models: String, wav: String, runs: Int) async throws {
    let file = try AVAudioFile(
        forReading: URL(filePath: wav), commonFormat: .pcmFormatFloat32, interleaved: false)
    let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    precondition(file.processingFormat.sampleRate == 16_000, "the file must be 16 kHz")
    let samples = Array(
        UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    let engine = WholeUnifiedEngine()
    let load = try await milliseconds {
        try await engine.loadModels(from: URL(filePath: models, directoryHint: .isDirectory))
    }
    let warm = try await milliseconds {
        _ = try await engine.transcribe([Float](repeating: 0, count: 16_000))
    }
    var text = ""
    var times: [Double] = []
    for _ in 0..<runs {
        times.append(try await milliseconds { text = try await engine.transcribe(samples) })
    }
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let result: [String: Any] = [
        "text": text, "audio_s": Double(samples.count) / 16_000, "model_load_ms": load,
        "warm_ms": warm, "total_ms": times.min()!, "runs": runs,
        "peak_memory_bytes": usage.ru_maxrss,
    ]
    let json = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    print(String(decoding: json, as: UTF8.self))
}
