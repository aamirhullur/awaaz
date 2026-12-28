import AwaazAudio
import Testing

@testable import Awaaz

// ADR 0011 D219
@Suite struct UnpluggedMicrophoneTests {
    private let builtIn = AudioDevice(
        id: 1, uid: "builtin", name: "MacBook Air Microphone", isDefault: true,
        transport: .builtIn)

    @Test func anUnpluggedMicrophoneIsNeverShownByItsIdentifier() {
        let list = MicrophoneList(devices: [builtIn], priority: ["AppleUSBAudio:1a2b", "builtin"])
        #expect(!list.entries.map(\.name).contains("AppleUSBAudio:1a2b"))
        #expect(list.entries.map(\.uid) == ["AppleUSBAudio:1a2b", "builtin"])
    }

    @Test func anUnpluggedMicrophoneKeepsTheNameItHadWhenPluggedIn() {
        let usb = AudioDevice(
            id: 2, uid: "usb", name: "Studio USB Microphone", isDefault: false, transport: .usb)
        let priority = ["usb", "builtin"]
        let plugged = MicrophoneList(devices: [builtIn, usb], priority: priority)
        let unplugged = MicrophoneList(
            devices: [builtIn], priority: priority, names: plugged.rankedNames)
        #expect(unplugged.entries.first?.name == "Studio USB Microphone")
        #expect(unplugged.entries.first?.isConnected == false)
        #expect(unplugged.rankedNames == plugged.rankedNames)
    }
}
