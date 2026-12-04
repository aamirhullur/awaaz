import AppKit
import AwaazAudio

// ADR 0010 D102
struct CallApp: Equatable, Hashable {
    let bundleID: String
    let name: String

    struct OpenApp: Equatable {
        let pid: pid_t
        let bundleID: String
        let policy: NSApplication.ActivationPolicy

        init(pid: pid_t, bundleID: String, policy: NSApplication.ActivationPolicy) {
            self.pid = pid
            self.bundleID = bundleID
            self.policy = policy
        }

        init?(_ app: NSRunningApplication) {
            guard let bundleID = app.bundleIdentifier else { return nil }
            self.init(pid: app.processIdentifier, bundleID: bundleID, policy: app.activationPolicy)
        }

        var canHoldACall: Bool { policy == .regular || policy == .accessory }
    }

    // ADR 0017 D24
    static func offered(
        processes: [AudioProcess], ownPID: pid_t, open: [OpenApp], name: (OpenApp) -> String?
    ) -> [CallApp] {
        let using = InputUse.apps(of: processes, ownPID: ownPID) { id in
            open.contains { $0.bundleID == id }
        }
        return using.compactMap { id -> CallApp? in
            guard !AppFlavor.isAwaaz(id) else { return nil }
            let instances = open.filter { $0.bundleID == id }
            guard !instances.isEmpty else {
                return InputUse.callDaemons.first { $0.apps.first == id }
                    .map { CallApp(bundleID: id, name: $0.name) }
            }
            guard let app = instances.first(where: \.canHoldACall), let name = name(app) else {
                return nil
            }
            return CallApp(bundleID: id, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    nonisolated static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}
