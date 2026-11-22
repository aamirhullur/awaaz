import AwaazParakeet
import Foundation
import os

// ADR 0014 D14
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
