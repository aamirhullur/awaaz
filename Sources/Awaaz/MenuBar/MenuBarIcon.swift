import AppKit
import Foundation
import os

/// The template images the menu bar shows for idle, listening, writing and paused, from the
/// resource bundle. Loaded once; macOS tints them for the light, dark and tinted menu bar appearances.
enum MenuBarIcon {
    static let idle = template(named: Brand.Symbol.menuBarIdle)
    static let listening = template(named: Brand.Symbol.menuBarListening)
    static let writing = template(named: Brand.Symbol.menuBarWriting)
    static let paused = template(named: Brand.Symbol.menuBarPaused)

    /// Builds one image from the 1x and 2x PNGs so the menu bar picks the right scale.
    private static func template(named name: String) -> NSImage {
        let size = NSSize(width: Brand.MenuBar.iconSize, height: Brand.MenuBar.iconSize)
        let image = NSImage(size: size)
        for suffix in ["", "@2x"] {
            guard
                let url = Bundle.module.url(
                    forResource: name + suffix, withExtension: "png", subdirectory: "Resources"),
                let rep = NSImageRep.imageReps(withContentsOf: url)?.first
            else {
                Logger.app.error("menu bar image missing: \(name + suffix, privacy: .public)")
                continue
            }
            rep.size = size
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }
}
