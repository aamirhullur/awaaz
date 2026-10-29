import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct HistoryRowTests {
    static func row(
        finalText: String = "Hello, world.", appName: String? = "Mail",
        bundleID: String? = "com.apple.mail", seconds: Int = 4
    ) -> HistoryRow {
        HistoryRow(
            TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                durationMs: seconds * 1000, rawText: "hello world", finalText: finalText,
                mode: .dictate, appBundleID: bundleID, appName: appName))
    }

    @Test func theProfileResolvesThroughTheEditedProfiles() {
        var mail = AppProfile.mail
        mail.tone = .casual
        let edited = ProfilesModel.merged(saved: [mail])
        #expect(Self.row().profile(in: ProfilesModel.resolver(for: edited)) == mail)
        #expect(Self.row().profile(in: ProfilesModel.resolver(for: AppProfile.defaults)) == .mail)
    }

    @Test func anUnlistedAppFallsBackToTheEditedDefault() {
        var fallback = AppProfile.default
        fallback.tone = .plain
        let row = Self.row(bundleID: "com.example.unlisted")
        #expect(row.profile(in: ProfilesModel.resolver(for: [.mail, fallback])) == fallback)
        #expect(row.profile(in: ProfilesModel.resolver(for: [.mail])) == .default)
    }

    @Test func historyNamesTheProfileTheProfilesModelHolds() {
        let history = HistoryModel(profiles: ProfilesModel())
        #expect(history.profile(for: Self.row()) == .mail)
        #expect(history.profile(for: Self.row(bundleID: nil)) == .default)
    }

    /// A take heard on `microphone`, connected by `transport` as the store keeps it.
    static func heard(
        on microphone: String, _ transport: String, bridgedMs: Int? = nil
    ) -> HistoryRow {
        HistoryRow(
            TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000), durationMs: 4000,
                rawText: "hello", finalText: "Hello.", mode: .dictate,
                microphone: microphone, microphoneTransport: transport, bridgedMs: bridgedMs))
    }

    @Test(
        "the microphone line names the device, how it was connected and the bridge's share",
        arguments: [
            ("MacBook Pro Microphone", "builtIn", nil, "MacBook Pro Microphone"),
            (
                "AirPods Pro", "bluetooth", 700,
                "AirPods Pro, Bluetooth (first 0.7 s on the Mac mic)"
            ),
            (
                "AirPods Pro", "bluetooth", 1260,
                "AirPods Pro, Bluetooth (first 1.3 s on the Mac mic)"
            ),
            ("AirPods Pro", "bluetooth", 0, "AirPods Pro, Bluetooth"),
            ("AirPods Pro", "bluetooth", 40, "AirPods Pro, Bluetooth"),
            ("AirPods Pro", "bluetooth", nil, "AirPods Pro, Bluetooth"),
            ("Yeti", "usb", nil, "Yeti, USB"),
            ("iPhone Microphone", "continuity", nil, "iPhone Microphone, Continuity"),
            ("Dock Mic", "thunderbolt", nil, "Dock Mic"),
        ] as [(String, String, Int?, String)])
    func microphoneLabel(name: String, transport: String, bridgedMs: Int?, expected: String) {
        #expect(Self.heard(on: name, transport, bridgedMs: bridgedMs).microphoneLabel == expected)
    }

    @Test func aTakeSavedBeforeTheMicrophoneWasKeptShowsNone() {
        let row = Self.row()
        #expect(row.microphoneLabel == nil)
        #expect(row.microphoneSymbol == nil)
    }

    @Test func onlyATakeOffTheMacsOwnMicrophoneGetsASymbolInTheList() {
        #expect(Self.heard(on: "MacBook Pro Microphone", "builtIn").microphoneSymbol == nil)
        #expect(
            Self.heard(on: "AirPods Pro", "bluetooth").microphoneSymbol
                == Brand.Symbol.takeHeadset)
        #expect(Self.heard(on: "Yeti", "usb").microphoneSymbol == Brand.Symbol.takeMicrophone)
    }
}
