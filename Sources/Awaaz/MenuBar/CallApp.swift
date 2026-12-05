import AppKit
import AwaazAudio

// ADR 0010 D102
struct CallApp: Equatable, Hashable {
    let bundleID: String
    let name: String

    nonisolated struct OpenApp: Equatable {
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
    static let neverCalls = [
        "com.apple.VoiceMemos": "Voice Memos",
        "com.apple.QuickTimePlayerX": "QuickTime Player",
        "com.granola.app": "Granola",
        "notion.id": "Notion",
        "com.otterai.desktop": "Otter",
        "video.fathom.electron": "Fathom",
        "com.loom.desktop": "Loom",
        "ai.krisp.krispMac": "Krisp",
        "com.rogueamoeba.audiohijack": "Audio Hijack",
        "com.rogueamoeba.Piezo": "Piezo",
        "com.electron.wispr-flow": "Wispr Flow",
        "com.superduper.superwhisper": "Superwhisper",
        "com.goodsnooze.MacWhisper": "MacWhisper",
    ]
    private static let neverCallIDs = Set(neverCalls.keys.map { $0.lowercased() })

    // ADR 0017 D24
    static func offered(
        processes: [AudioProcess], ownPID: pid_t, open: [OpenApp], name: (OpenApp) -> String?
    ) -> [CallApp] {
        let using = InputUse.apps(of: processes, ownPID: ownPID) { id in
            open.contains { $0.bundleID == id }
        }
        return using.compactMap { id -> CallApp? in
            guard !AppFlavor.isAwaaz(id), !neverCallIDs.contains(id.lowercased()),
                let app = open.first(where: { $0.bundleID == id && $0.canHoldACall }),
                let name = name(app)
            else { return nil }
            return CallApp(bundleID: id, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // ADR 0010 D102
    static func offeredNow(
        reading: @Sendable () -> [AudioProcess] = InputUse.recordingNow,
        open: () -> [OpenApp] = {
            NSWorkspace.shared.runningApplications.compactMap(OpenApp.init)
        },
        name: (OpenApp) -> String? = {
            NSRunningApplication(processIdentifier: $0.pid)?.localizedName
        }
    ) async -> [CallApp] {
        let processes = await read(reading)
        return offered(processes: processes, ownPID: getpid(), open: open(), name: name)
    }

    @concurrent private static func read(
        _ reading: @Sendable () -> [AudioProcess]
    ) async -> [AudioProcess] {
        reading()
    }

    nonisolated static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}
