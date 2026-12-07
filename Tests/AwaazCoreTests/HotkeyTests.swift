import AwaazCore
import Foundation
import Testing

@Suite struct HotkeyTests {
    @Test("names read as the keys are printed, in the order macOS prints them")
    func names() {
        #expect(Hotkey.fnGlobe.name == "Fn")
        #expect(Hotkey.rightOption.name == "Right Option")
        #expect(
            Hotkey.modifierKeys([.rightCommand, .fn, .leftControl]).name
                == "Fn+Left Control+Right Command")
        #expect(
            Hotkey.keyCombo(keyCode: 2, key: "D", modifiers: [.command, .shift, .option]).name
                == "Option+Shift+Command+D")
        #expect(Hotkey.keyCombo(keyCode: 96, key: "F5", modifiers: []).name == "F5")
    }

    @Test("only a hotkey with Fn in it needs the Globe key out of the way")
    func usesFn() {
        #expect(Hotkey.fnGlobe.usesFn)
        #expect(Hotkey.modifierKeys([.fn, .leftShift]).usesFn)
        #expect(!Hotkey.rightOption.usesFn)
        #expect(!Hotkey.keyCombo(keyCode: 2, key: "D", modifiers: [.command]).usesFn)
    }

    @Test(
        "every hotkey round-trips through the stored settings",
        arguments: [
            Hotkey.fnGlobe, .rightOption, .modifierKeys([.leftControl, .leftOption]),
            .keyCombo(keyCode: 49, key: "Space", modifiers: [.control, .option]),
        ])
    func roundTrip(hotkey: Hotkey) {
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "HotkeyTests.\(UUID())")!
        Settings(hotkey: hotkey).save(to: defaults)
        #expect(Settings.load(from: defaults).hotkey == hotkey)
    }

    @Test(
        "the two names older builds stored still decode",
        arguments: [
            ("fnGlobe", Hotkey.fnGlobe), ("rightOption", Hotkey.rightOption),
        ])
    func legacy(stored: String, hotkey: Hotkey) {
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "HotkeyTests.\(UUID())")!
        defaults.set(["hotkey": stored, "saveAudio": false], forKey: Settings.defaultsKey)
        let settings = Settings.load(from: defaults)
        #expect(settings.hotkey == hotkey)
        #expect(!settings.saveAudio)
    }

    @Test("a hotkey this build cannot read falls back to Fn and keeps every other setting")
    func unreadable() {
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "HotkeyTests.\(UUID())")!
        defaults.set(
            ["hotkey": ["modifierKeys": ["hyper"]], "saveAudio": false],
            forKey: Settings.defaultsKey)
        let settings = Settings.load(from: defaults)
        #expect(settings.hotkey == .fnGlobe)
        #expect(!settings.saveAudio)
    }
}
