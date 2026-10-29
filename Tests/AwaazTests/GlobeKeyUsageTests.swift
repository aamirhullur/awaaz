import AwaazCore
import Testing

@testable import Awaaz

@Suite struct GlobeKeyUsageTests {
    @Test(
        "the stored integer maps to the Press Globe key to choice",
        arguments: [
            (0 as Int?, GlobeKeyUsage.doNothing),
            (1, .changeInputSource),
            (2, .showEmojiAndSymbols),
            (3, .startDictation),
            (nil, .systemDefault),
            (4, .systemDefault),
            (-1, .systemDefault),
        ])
    func storedValueMaps(stored: Int?, expected: GlobeKeyUsage) {
        #expect(GlobeKeyUsage(storedValue: stored) == expected)
    }

    @Test("Do Nothing shows as done")
    func doNothingIsGranted() {
        guard case .granted(let label) = GlobeKeyUsage(storedValue: 0).rowState(openSettings: {})
        else {
            Issue.record("expected the granted state")
            return
        }
        #expect(label == "Set to Do Nothing")
    }

    @Test(
        "every other choice, and a missing key, offers the Keyboard pane",
        arguments: [1, 2, 3, nil, 9] as [Int?])
    func othersOpenKeyboardSettings(stored: Int?) {
        var opened = false
        let state = GlobeKeyUsage(storedValue: stored).rowState { opened = true }
        guard case .action(let label, let prominent, let action) = state else {
            Issue.record("expected an action")
            return
        }
        #expect(label == "Open Keyboard Settings")
        #expect(!prominent)
        action()
        #expect(opened)
    }

    @Test("the row shows and counts only while the hotkey is Fn")
    func rowFollowsTheHotkey() {
        #expect(PermissionsModel.showsGlobeKey(hotkey: .fnGlobe))
        #expect(!PermissionsModel.showsGlobeKey(hotkey: .rightOption))
        #expect(PermissionsModel.isGlobeKeyDone(hotkey: .fnGlobe, globeKey: .doNothing))
        #expect(!PermissionsModel.isGlobeKeyDone(hotkey: .fnGlobe, globeKey: .showEmojiAndSymbols))
        #expect(!PermissionsModel.isGlobeKeyDone(hotkey: .fnGlobe, globeKey: .systemDefault))
        #expect(!PermissionsModel.isGlobeKeyDone(hotkey: .fnGlobe, globeKey: nil))
        for globeKey in [GlobeKeyUsage.doNothing, .startDictation, .systemDefault, nil] {
            #expect(PermissionsModel.isGlobeKeyDone(hotkey: .rightOption, globeKey: globeKey))
        }
    }
}
