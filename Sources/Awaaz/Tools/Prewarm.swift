import AwaazParakeet
import Foundation

// ADR 0014 D14
nonisolated enum Prewarm {
    static func run() async throws {
        guard let unified = EnglishModels.recognizer else {
            print("prewarm: no Unified models in this build or downloaded yet")
            return
        }
        let started = ContinuousClock.now
        await unified.warmUp()
        let seconds = (ContinuousClock.now - started).seconds
        switch await unified.currentReadiness {
        case .ready:
            print("prewarm: English models ready in \(String(format: "%.1f", seconds)) s")
        case .failed(let reason):
            throw Quit.JobFailure(message: "prewarm: English models failed: \(reason)")
        case .preparing:
            throw Quit.JobFailure(message: "prewarm: English models still preparing")
        }
    }
}
