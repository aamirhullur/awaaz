import AppKit
import AwaazAudio
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import Awaaz

// ADR 0017 D24
@Suite struct CallAppTests {
    final class Mac {
        let bundles: AppBundles
        private(set) var processes: [AudioProcess] = []
        private(set) var openApps: [CallApp.OpenApp] = []
        private var names: [pid_t: String] = [:]
        private(set) var named: [String] = []

        init() throws {
            bundles = try AppBundles()
        }

        func open(
            _ name: String, id: String, policy: NSApplication.ActivationPolicy = .regular
        ) throws {
            try bundles.install(name, id: id)
            let pid = pid_t(1000 + openApps.count)
            openApps.append(CallApp.OpenApp(pid: pid, bundleID: id, policy: policy))
            names[pid] = name
        }

        func onMicrophone(_ bundleID: String, at executable: String) {
            let pid = pid_t(2000 + processes.count)
            processes.append(
                AudioProcess(
                    object: AudioObjectID(pid), pid: pid, bundleID: bundleID,
                    executable: executable, isPlaying: false, isRecording: true))
        }

        func onMicrophone(_ bundleID: String, inside app: String, at executable: String) {
            onMicrophone(bundleID, at: bundles.path(app, executable))
        }

        func offered() -> [String] {
            CallApp.offered(processes: processes, ownPID: 1, open: openApps) { app in
                self.named.append(app.bundleID)
                return self.names[app.pid]
            }
            .map(MeetingMenu.recordTitle)
        }
    }

    enum Case: String, CaseIterable, CustomTestStringConvertible {
        case chromeHelperOnAMeetCall, accessorySoftphone, softphoneAudioOutsideItsApp
        case recorderToolWithNoOpenApp, backgroundOnlyApp, coreSpeech, avconferencedForFaceTime
        case awaazDev, voiceMemos, granolaTakingNotes, krispBesideASlackCall
        case recorderWhoseIdHasOtherCapitals

        var testDescription: String { rawValue }
    }

    @Test(arguments: Case.allCases)
    func onlyAnAppThatCanHoldACallIsOffered(_ scene: Case) throws {
        let mac = try Mac()
        defer { mac.bundles.remove() }
        let expected: [String]
        switch scene {
        case .chromeHelperOnAMeetCall:
            try mac.open("Google Chrome", id: "com.google.Chrome")
            mac.onMicrophone(
                "com.google.Chrome.helper", inside: "Google Chrome",
                at: "Contents/Frameworks/Google Chrome Framework.framework/Versions/142.0/"
                    + "Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
            expected = ["Record Google Chrome Call"]
        case .accessorySoftphone:
            try mac.open("Softphone", id: "com.example.softphone", policy: .accessory)
            mac.onMicrophone(
                "com.example.softphone", inside: "Softphone", at: "Contents/MacOS/Softphone")
            expected = ["Record Softphone Call"]
        case .softphoneAudioOutsideItsApp:
            try mac.open("Softphone", id: "com.acme.softphone")
            mac.onMicrophone(
                "com.acme.softphone", at: "/Library/Application Support/Acme/SoftphoneAudio")
            expected = ["Record Softphone Call"]
        case .recorderToolWithNoOpenApp:
            mac.onMicrophone("recorder", at: "/usr/local/bin/recorder")
            expected = []
        case .backgroundOnlyApp:
            try mac.open("Sync Agent", id: "com.example.syncagent", policy: .prohibited)
            mac.onMicrophone(
                "com.example.syncagent", inside: "Sync Agent", at: "Contents/MacOS/Sync Agent")
            expected = []
        case .coreSpeech:
            mac.onMicrophone(
                "com.apple.CoreSpeech",
                at: "/System/Library/PrivateFrameworks/CoreSpeech.framework/corespeechd")
            expected = []
        case .avconferencedForFaceTime:
            try mac.open("FaceTime", id: "com.apple.FaceTime")
            mac.onMicrophone("com.apple.avconferenced", at: "/usr/libexec/avconferenced")
            expected = []
        case .awaazDev:
            try mac.open("Awaaz Dev", id: "com.razah.awaaz.dev")
            mac.onMicrophone(
                "com.razah.awaaz.dev", inside: "Awaaz Dev", at: "Contents/MacOS/Awaaz Dev")
            expected = []
        case .voiceMemos:
            try mac.open("Voice Memos", id: "com.apple.VoiceMemos")
            mac.onMicrophone(
                "com.apple.VoiceMemos", inside: "Voice Memos", at: "Contents/MacOS/VoiceMemos")
            expected = []
        case .granolaTakingNotes:
            try mac.open("Granola", id: "com.granola.app")
            try mac.open("Google Chrome", id: "com.google.Chrome")
            mac.onMicrophone("com.granola.app", inside: "Granola", at: "Contents/MacOS/Granola")
            expected = []
        case .krispBesideASlackCall:
            try mac.open("Slack", id: "com.tinyspeck.slackmacgap")
            try mac.open("Krisp", id: "ai.krisp.krispMac", policy: .accessory)
            mac.onMicrophone(
                "com.tinyspeck.slackmacgap.helper", inside: "Slack",
                at: "Contents/Frameworks/Slack Helper.app/Contents/MacOS/Slack Helper")
            mac.onMicrophone("ai.krisp.krispMac", inside: "Krisp", at: "Contents/MacOS/krisp")
            expected = ["Record Slack Call"]
        case .recorderWhoseIdHasOtherCapitals:
            try mac.open("MacWhisper", id: "com.goodsnooze.macwhisper")
            mac.onMicrophone(
                "com.goodsnooze.macwhisper", inside: "MacWhisper", at: "Contents/MacOS/MacWhisper")
            expected = []
        }
        #expect(mac.offered() == expected)
    }

    @Test func onlyTheAppsOnTheMicrophoneAreNamed() throws {
        let mac = try Mac()
        defer { mac.bundles.remove() }
        try mac.open("Finder", id: "com.apple.finder")
        try mac.open("Music", id: "com.apple.Music")
        try mac.open("Google Chrome", id: "com.google.Chrome")
        try mac.open("Softphone", id: "com.example.softphone", policy: .accessory)
        mac.onMicrophone(
            "com.google.Chrome.helper", inside: "Google Chrome",
            at: "Contents/Frameworks/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
        mac.onMicrophone("com.apple.CoreSpeech", at: "/usr/libexec/corespeechd")
        #expect(mac.offered() == ["Record Google Chrome Call"])
        #expect(mac.named == ["com.google.Chrome"])
    }

    // ADR 0010 D102
    @Test @MainActor func theMicrophoneIsReadOffTheMainThread() async {
        let onMain = Mutex<Bool?>(nil)
        let offered = await CallApp.offeredNow(
            reading: {
                onMain.withLock { $0 = Thread.isMainThread }
                return []
            }, open: { [] }, name: { _ in nil })
        #expect(offered.isEmpty)
        #expect(onMain.withLock { $0 } == false)
    }
}
