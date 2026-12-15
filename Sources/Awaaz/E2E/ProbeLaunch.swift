import AwaazAudio
import Foundation
import os

// ADR 0013 D403
nonisolated enum ProbeLaunch {
    static let flag = "--e2e-probe-system-audio"

    static func report(bundleID: String?, arguments: [String]) -> URL? {
        guard bundleID == E2EMode.bundleID, let index = arguments.firstIndex(of: flag),
            arguments.indices.contains(index + 1)
        else { return nil }
        let path = arguments[index + 1]
        guard path.hasPrefix("/"), path.count > 1 else { return nil }
        return URL(filePath: path)
    }

    @MainActor static func runIfAsked() {
        guard
            let report = report(
                bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)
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
