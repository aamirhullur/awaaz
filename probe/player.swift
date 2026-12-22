import AVFoundation
import Foundation

let args = CommandLine.arguments
func value(_ flag: String) -> String? {
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}
nonisolated func listening() -> AVAudioNodeTapBlock { { _, _ in } }
setvbuf(stdout, nil, _IOLBF, 0)
let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: args[1]))
if let device = value("--device") { player.currentDevice = device }
if args.contains("--loop") { player.numberOfLoops = -1 }
let engine = AVAudioEngine()
if args.contains("--mic") {
    engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil, block: listening())
    try engine.start()
    print("microphone open: \(engine.isRunning)")
}
print("play \(player.play()) at \(Date().timeIntervalSince1970)")
let end = Date().addingTimeInterval(value("--seconds").flatMap(Double.init) ?? 3600)
while Date() < end, player.isPlaying { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
print("stop at \(Date().timeIntervalSince1970)")
