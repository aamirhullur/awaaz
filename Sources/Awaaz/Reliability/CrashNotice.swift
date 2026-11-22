import Foundation
import UserNotifications
import os

// ADR 0012 D7
enum CrashNotice {
    static let toldKey = "crashesTold"
    // ADR 0012 D8
    static let recordKey = "crashes"
    // ADR 0012 D9
    static let freshFor: TimeInterval = 15 * 60
    // ADR 0012 D10
    nonisolated static let reportWait: Duration = .seconds(30)

    private static let logger = Logger(subsystem: Logger.subsystem, category: "watchdog")

    static func start(defaults: UserDefaults = .standard, now: Date = .now) {
        guard let (latest, count) = untold(in: defaults, now: now) else { return }
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Awaaz"
        let executable = Bundle.main.executableURL?.lastPathComponent ?? name
        Task {
            let report = await report(near: latest.at, executable: executable)
            let cause = report.flatMap { cause(ofReport: $0.text, executable: executable) }
            logger.fault(
                "crashed: \(latest.reason, privacy: .public), \(cause ?? "no report found", privacy: .public), report \(report?.url.path(percentEncoded: false) ?? "none", privacy: .public)"
            )
            await post(
                title: "\(name) crashed and restarted",
                body: body(count: count, reason: latest.reason, cause: cause))
        }
    }

    static func untold(
        in defaults: UserDefaults, now: Date
    ) -> (
        latest: (at: Date, reason: String), count: Int
    )? {
        let crashes = recorded(in: defaults)
        let told = defaults.double(forKey: toldKey)
        guard let latest = crashes.last, latest.at.timeIntervalSince1970 > told else { return nil }
        defaults.set(latest.at.timeIntervalSince1970, forKey: toldKey)
        let fresh = crashes.filter {
            $0.at.timeIntervalSince1970 > told && now.timeIntervalSince($0.at) < freshFor
        }
        guard let newest = fresh.last else { return nil }
        return (newest, fresh.count)
    }

    static func recorded(in defaults: UserDefaults) -> [(at: Date, reason: String)] {
        (defaults.array(forKey: recordKey) as? [[String: Any]] ?? []).compactMap { entry in
            guard let at = entry["at"] as? Double, let reason = entry["reason"] as? String
            else { return nil }
            return (Date(timeIntervalSince1970: at), reason)
        }
    }

    nonisolated static func body(count: Int, reason: String, cause: String?) -> String {
        let what = cause ?? "It ended with \(reason)."
        let times = count > 1 ? "It crashed \(count) times. Last: " : ""
        return times + what + " The report is in Console, under Crash Reports."
    }

    // ADR 0012 D11
    @concurrent
    nonisolated static func report(
        near date: Date, executable: String
    ) async -> (
        url: URL, text: String
    )? {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Logs/DiagnosticReports")
        let clock = ContinuousClock()
        let deadline = clock.now + reportWait
        while true {
            if let url = newestReport(in: folder, executable: executable, since: date - 10),
                let text = try? String(contentsOf: url, encoding: .utf8)
            {
                return (url, text)
            }
            guard clock.now < deadline else { return nil }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    nonisolated private static func newestReport(
        in folder: URL, executable: String, since: Date
    )
        -> URL?
    {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return
            files
            .filter {
                $0.lastPathComponent.hasPrefix(executable + "-") && $0.pathExtension == "ips"
            }
            .compactMap { url -> (URL, Date)? in
                guard
                    let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate, modified >= since
                else { return nil }
                return (url, modified)
            }
            .max { $0.1 < $1.1 }?.0
    }

    // ADR 0012 D12
    nonisolated static func cause(ofReport text: String, executable: String) -> String? {
        let parts = text.split(separator: "\n", maxSplits: 1)
        guard parts.count == 2,
            let body = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8))
                as? [String: Any]
        else { return nil }
        let exception = body["exception"] as? [String: Any]
        let kind = exception?["signal"] as? String ?? exception?["type"] as? String ?? "A crash"
        let threads = body["threads"] as? [[String: Any]] ?? []
        let images = body["usedImages"] as? [[String: Any]] ?? []
        let crashed = body["faultingThread"] as? Int ?? 0
        let frames = threads.indices.contains(crashed) ? threads[crashed]["frames"] : nil
        let own = (frames as? [[String: Any]] ?? []).first { frame in
            guard let index = frame["imageIndex"] as? Int, images.indices.contains(index),
                frame["symbol"] is String
            else { return false }
            return images[index]["name"] as? String == executable
        }
        guard let own, let symbol = own["symbol"] as? String else { return "\(kind)." }
        var place = ""
        if let file = own["sourceFile"] as? String, file.hasSuffix(".swift") {
            place = (own["sourceLine"] as? Int).map { " (\(file):\($0))" } ?? " (\(file))"
        }
        return "\(kind) in \(readable(symbol))\(place)."
    }

    nonisolated static func readable(_ symbol: String) -> String {
        let wrappers = [
            "partial apply for ", "thunk for ", "specialized ", "static ", "closure #",
            "implicit closure #", "@objc ",
        ]
        var text = symbol
        var changed = true
        while changed {
            changed = false
            for wrapper in wrappers where text.hasPrefix(wrapper) {
                text.removeFirst(wrapper.count)
                if wrapper.hasSuffix("#"), let range = text.range(of: " in ") {
                    text.removeSubrange(text.startIndex..<range.upperBound)
                }
                changed = true
            }
        }
        return text
    }

    private static func post(title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                logger.error("crash notice: notifications are off for the app")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            try await center.add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            )
        } catch {
            logger.error("crash notice not posted: \(error.localizedDescription, privacy: .public)")
        }
    }
}
