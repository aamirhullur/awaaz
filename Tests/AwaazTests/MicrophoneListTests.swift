import AwaazAudio
import Testing

@testable import Awaaz

@Suite struct MicrophoneListTests {
    private let builtIn = AudioDevice(
        id: 1, uid: "builtin", name: "MacBook Air Microphone", isDefault: true,
        transport: .builtIn)
    private let iPhone = AudioDevice(
        id: 2, uid: "iphone", name: "iPhone Microphone", isDefault: false,
        transport: .continuity)

    @Test func rankedDevicesComeFirstThenTheRest() {
        let list = MicrophoneList(devices: [builtIn, iPhone], priority: ["iphone", "gone"])
        #expect(list.entries.map(\.uid) == ["iphone", "gone", "builtin"])
        #expect(list.entries.map(\.isConnected) == [true, false, true])
        #expect(list.current == iPhone)
    }

    @Test func seedingPutsTheDefaultFirst() {
        let list = MicrophoneList(devices: [iPhone, builtIn], priority: [])
        #expect(list.seededPriority == ["builtin", "iphone"])
        #expect(list.current == builtIn)
    }

    @Test func subtitlesNameTheKind() throws {
        let list = MicrophoneList(devices: [builtIn, iPhone], priority: ["missing"])
        let entries = Dictionary(uniqueKeysWithValues: list.entries.map { ($0.uid, $0) })
        let builtInEntry = try #require(entries["builtin"])
        #expect(MicrophoneList.subtitle(for: builtInEntry, inUse: true) == "Built-in, in use.")
        #expect(MicrophoneList.subtitle(for: builtInEntry, inUse: false) == "Built-in.")
        let iPhoneEntry = try #require(entries["iphone"])
        #expect(
            MicrophoneList.subtitle(for: iPhoneEntry, inUse: false)
                == "Continuity. Skipped when it refuses to start.")
        let missing = try #require(entries["missing"])
        #expect(MicrophoneList.subtitle(for: missing, inUse: false) == "Not connected.")
    }
}
