import CoreML
import FluidAudio
import Foundation

let args = CommandLine.arguments
let home = URL(fileURLWithPath: args[1])
let units: MLComputeUnits = ["ane": .cpuAndNeuralEngine, "cpu": .cpuOnly, "gpu": .cpuAndGPU][
    args[2]]!
let limit = Double(args[3])!

func cpu() -> Double {
    var r = rusage()
    getrusage(RUSAGE_SELF, &r)
    return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(
        r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
}
func footprint() -> Int {
    var i = task_vm_info_data_t()
    var n = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &i) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n)
        }
    }
    return Int(i.phys_footprint / 1_048_576)
}
func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

struct Clip: Decodable {
    let file: String
    let set: String
    let seconds: Double
}
var clips: [(URL, Clip)] = []
for d in args[4...].map({ URL(fileURLWithPath: $0) }) {
    for l in try String(contentsOf: d.appending(path: "manifest.jsonl"), encoding: .utf8).split(
        separator: "\n")
    {
        let c = try JSONDecoder().decode(Clip.self, from: Data(l.utf8))
        if !c.set.hasSuffix("-tight") { clips.append((d, c)) }
    }
}
clips = (0..<7).flatMap { k in clips.enumerated().filter { $0.offset % 7 == k }.map(\.element) }

var t = Date()
let models = try await CoherePipeline.loadModels(
    encoderDir: home, decoderDir: home, vocabDir: home, model: .transcribe2Nano,
    computeUnits: units,
    wordTimestamps: false)
say(
    "loaded in \(Date().timeIntervalSince(t)) s, decoder \(models.decoderVariant), \(footprint()) MB"
)
let pipeline = CoherePipeline()
let began = Date()
for (d, c) in clips {
    let samples = try AudioConverter().resampleAudioFile(path: d.appending(path: c.file).path)
    t = Date()
    let before = cpu()
    let r = try await pipeline.transcribe(audio: samples, models: models)
    let row: [String: Any] = [
        "from": d.lastPathComponent, "file": c.file, "seconds": c.seconds, "text": r.text,
        "ms": Int(Date().timeIntervalSince(t) * 1000), "cpu_ms": Int((cpu() - before) * 1000),
        "encoder_ms": Int(r.encoderSeconds * 1000), "decoder_ms": Int(r.decoderSeconds * 1000),
        "tokens": r.tokenIds.count, "mb": footprint(),
    ]
    print(String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self))
    if Date().timeIntervalSince(began) > limit { break }
}
