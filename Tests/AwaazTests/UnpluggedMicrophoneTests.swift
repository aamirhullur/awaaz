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
}
