import AwaazCore
import Foundation
import Testing

@testable import Awaaz

@Suite struct AppFlavorTests {
    @Test func theBundleIDPicksTheFlavor() {
        #expect(AppFlavor(bundleID: "com.razah.awaaz") == .prod)
        #expect(AppFlavor(bundleID: "com.razah.awaaz.dev") == .dev)
        #expect(AppFlavor(bundleID: nil) == .unbundled)
    }

    @Test func everyFlavorHasItsOwnDataFolder() {
        let folders = [AppFlavor.prod, .dev, .unbundled].map(\.dataFolderName)
        #expect(folders == ["Awaaz", "Awaaz Dev", "Awaaz-dev"])
    }

    @Test func devStartsOnRightOptionSoFnStaysWithAwaaz() {
        #expect(AppFlavor.prod.defaultSettings.hotkey == .fnGlobe)
        #expect(AppFlavor.dev.defaultSettings.hotkey == .rightOption)
    }

    @Test func onlyDevEverYieldsTheHotkey() {
        #expect(!AppFlavor.prod.yieldsHotkey(.fnGlobe))
        #expect(!AppFlavor.unbundled.yieldsHotkey(.fnGlobe))
    }

    @Test func onlyDevNamesItselfInTheWindowsAndTheSidebar() {
        #expect(AppFlavor.dev.tag == "DEV")
        #expect(AppFlavor.prod.tag == nil)
        #expect(AppFlavor.unbundled.tag == nil)
        #expect(AppFlavor.dev.windowTitle == "Awaaz Dev")
        #expect(AppFlavor.prod.windowTitle == "awaaz")
        #expect(AppFlavor.dev.windowTitle("Today") == "Today - Awaaz Dev")
        #expect(AppFlavor.prod.windowTitle("Today") == "Today")
        #expect(AppFlavor.unbundled.windowTitle("General") == "General")
    }

    /// The test host has no bundle id, so its windows draw as Awaaz's.
    @Test func theTestHostShowsNoTag() {
        #expect(AppFlavor.shown == .unbundled)
    }
}
