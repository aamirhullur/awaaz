import AwaazParakeet
import Foundation
import os

/// `--prewarm`: loads the English models as a launch does and quits, so the Neural Engine
/// compiles a new model before the app opens rather than on the first takes after it. The
/// build scripts run it from the installed bundle (script/run.sh, script/release.sh); the same
/// bundle id means the same settled model folder and the same compile cache the app reads.
/// Prints how long each load took; exit 0 when the streaming models are ready.
nonisolated enum Prewarm {
    static func run(latency: UnifiedLatency) async -> Int32 {
        guard let unified = EnglishModels.recognizer else {
            print("prewarm: no Unified models in this build or downloaded yet")
            return 0
        }
        let started = ContinuousClock.now
        await unified.setLatency(latency)
        await unified.warmUp()
        let seconds = (ContinuousClock.now - started).seconds
        switch await unified.currentReadiness {
        case .ready:
            print("prewarm: English models ready in \(String(format: "%.1f", seconds)) s")
            return 0
        case .failed(let reason):
            FileHandle.standardError.write(Data("prewarm: English models failed: \(reason)\n".utf8))
            return 1
        case .preparing:
            FileHandle.standardError.write(Data("prewarm: English models still preparing\n".utf8))
            return 1
        }
    }
}
