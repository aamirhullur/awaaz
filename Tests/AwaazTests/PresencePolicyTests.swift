import AppKit
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@Suite struct PresencePolicyTests {
    @Test(arguments: [
        (true, NSApplication.ActivationPolicy.regular),
        (false, .accessory),
    ])
    func theDockIconFollowsTheSettingAlone(
        showsInDock: Bool, expected: NSApplication.ActivationPolicy
    ) {
        #expect(PresencePolicy.activationPolicy(showsInDock: showsInDock) == expected)
    }

    @Test func aTitledWindowOnScreenCounts() {
        #expect(
            PresencePolicy.countsAsOpen(
                isTitled: true, isPanel: false, isVisible: true, isMiniaturized: false))
    }

    @Test func aMiniaturizedWindowStillCounts() {
        #expect(
            PresencePolicy.countsAsOpen(
                isTitled: true, isPanel: false, isVisible: false, isMiniaturized: true))
    }

    @Test func aClosedWindowDoesNotCount() {
        #expect(
            !PresencePolicy.countsAsOpen(
                isTitled: true, isPanel: false, isVisible: false, isMiniaturized: false))
    }

    @Test(arguments: [(false, false), (false, true), (true, true)])
    func thePillAndOtherPanelsNeverCount(isTitled: Bool, isPanel: Bool) {
        #expect(
            !PresencePolicy.countsAsOpen(
                isTitled: isTitled, isPanel: isPanel, isVisible: true, isMiniaturized: false))
    }

    @Test(arguments: [
        (true, true, false, false),
        (false, true, true, false),
        (true, false, false, true),
    ])
    func theLastPlaceLeftIsHeldOn(
        showsInDock: Bool, showsInMenuBar: Bool, holdsMenuBar: Bool, holdsDock: Bool
    ) {
        #expect(
            PresencePolicy.holdsMenuBar(showsInDock: showsInDock, showsInMenuBar: showsInMenuBar)
                == holdsMenuBar)
        #expect(
            PresencePolicy.holdsDock(showsInDock: showsInDock, showsInMenuBar: showsInMenuBar)
                == holdsDock)
    }

    @Test(arguments: [
        (true, true, true),
        (false, true, true),
        (true, false, false),
        (false, false, true),
    ])
    func aLaunchWithBothOffTurnsTheIconBackOn(
        showsInDock: Bool, showsInMenuBar: Bool, expected: Bool
    ) {
        #expect(
            PresencePolicy.launchShowsInMenuBar(
                showsInDock: showsInDock, showsInMenuBar: showsInMenuBar) == expected)
    }

    @MainActor
    @Test func theHeldNotesAreAsciiAndCalm() {
        for note in [SettingsGeneralSection.menuBarHeldNote, SettingsGeneralSection.dockHeldNote] {
            let isASCII = note.unicodeScalars.allSatisfy { $0.isASCII }
            #expect(isASCII)
            #expect(note.contains("awaaz"))
            #expect(!note.contains("Awaaz"))
            #expect(!note.contains("!"))
        }
    }
}

@MainActor
@Suite struct PresenceTests {
    private let defaults = TestDefaults()

    @Test func bothAreOnWhenNothingIsStored() throws {
        let presence = Presence(defaults: defaults)
        #expect(presence.showsInMenuBar)
        #expect(presence.showsInDock)
    }

    @Test func theMenuBarSettingIsSavedAndReadBack() throws {
        Presence(defaults: defaults).showsInMenuBar = false
        #expect(!Presence(defaults: defaults).showsInMenuBar)
        #expect(Presence(defaults: defaults).showsInDock)
    }

    @Test func theDockSettingIsReadBack() throws {
        defaults.set(false, forKey: SettingsKey.showsInDock)
        #expect(!Presence(defaults: defaults).showsInDock)
    }

    // ADR 0010 D94
    @Test func bothOffAtLaunchTurnsTheIconBackOn() throws {
        defaults.set(false, forKey: SettingsKey.showsInMenuBar)
        defaults.set(false, forKey: SettingsKey.showsInDock)
        let presence = Presence(defaults: defaults, appliesPolicy: false)
        #expect(presence.showsInMenuBar)
        #expect(!presence.showsInDock)
        #expect(defaults.object(forKey: SettingsKey.showsInMenuBar) as? Bool == true)
    }

    @Test func theIconOffWithTheDockOnIsKept() throws {
        defaults.set(false, forKey: SettingsKey.showsInMenuBar)
        let presence = Presence(defaults: defaults, appliesPolicy: false)
        #expect(!presence.showsInMenuBar)
        #expect(presence.showsInDock)
    }
}
