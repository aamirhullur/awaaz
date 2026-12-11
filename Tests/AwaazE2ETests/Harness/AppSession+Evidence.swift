import AwaazTestSupport
import Foundation

extension AppSession {
    // ADR 0013 D420
    static let logLimit: Duration = .seconds(60)

    // ADR 0013 D420
    func keepEvidence() async {
        let kept = artifacts.appending(path: "app", directoryHint: .isDirectory)
        let files = FileManager.default
        try? files.createDirectory(at: kept, withIntermediateDirectories: true)
        let written =
            (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for file in written where file.pathExtension == "txt" {
            try? files.copyItem(at: file, to: kept.appending(path: file.lastPathComponent))
        }
        guard let process = Bundle(url: E2EEnvironment.appBundle)?.executableURL?.lastPathComponent
        else { return }
        let log = try? await ChildProcess(
            URL(filePath: "/usr/bin/log"),
            [
                "show", "--start", Self.logStart(now.addingTimeInterval(-1)),
                "--predicate", "process == \"\(process)\"", "--info", "--debug",
                "--style", "compact",
            ], errorsInOutput: true
        ).finished(within: Self.logLimit)
        guard let log else { return }
        try? (log.text + (log.succeeded ? "" : "\n\(log.report)\n")).write(
            to: kept.appending(path: "app.log"), atomically: true, encoding: .utf8)
    }

    static func logStart(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}
