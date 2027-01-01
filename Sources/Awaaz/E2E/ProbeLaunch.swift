import AwaazAudio
import Foundation
import os

// ADR 0013 D403
nonisolated enum ProbeLaunch {
    static let flag = "--e2e-probe-system-audio"

    @MainActor static func runIfAsked() {
        guard E2EMode.isE2EBundle,
            let report = CommandLine.arguments.absolutePath(after: flag)
                .map({ URL(filePath: $0) })
        else { return }
        Task {
            let lines = await SystemAudioProbe.report(
                scratch: report.deletingLastPathComponent())
            do {
                try Data((lines.joined(separator: "\n") + "\n").utf8).write(
                    to: report, options: .atomic)
            } catch {
                Logger.app.error("probe report not written: \(error)")
            }
            Quit.end(0)
        }
        dispatchMain()
    }
}
