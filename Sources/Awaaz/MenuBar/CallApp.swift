import AppKit
import AwaazMeetings

// ADR 0010 D102
struct CallApp: Equatable, Hashable {
    let bundleID: String
    let name: String
    let title: String

    init(bundleID: String, name: String, title: String? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.title = title ?? "\(name) Call"
    }

    // ADR 0017 D33
    init(_ call: CallWatch.Call) {
        self.init(bundleID: call.bundleID, name: call.appName, title: call.name)
    }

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
        "com.obsproject.obs-studio": "OBS",
        "pl.maketheweb.cleanshotx": "CleanShot X",
        "com.timpler.screenstudio": "Screen Studio",
        "com.apple.garageband10": "GarageBand",
        "com.apple.logic10": "Logic Pro",
        "com.apple.mainstage3": "MainStage",
        "com.apple.Siri": "Siri",
        "com.apple.inputmethod.ironwood": "Dictation",
        "com.apple.speech.SpeechRecognitionServer": "Speech Recognition Server",
    ]
    static let neverCallIDs = Set(neverCalls.keys.map { $0.lowercased() })

    // ADR 0017 D24
    static func users(
        of apps: Set<String>, open: [OpenApp], name: (OpenApp) -> String?
    ) -> [(app: OpenApp, name: String)] {
        apps.sorted().compactMap { id in
            guard let app = open.first(where: { $0.bundleID == id && $0.canHoldACall }),
                let name = name(app)
            else { return nil }
            return (app, name)
        }
    }

    nonisolated static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}
