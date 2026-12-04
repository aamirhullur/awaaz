import AppKit
import Foundation
import os

// ADR 0010 D54
enum MenuBarIcon {
    static let idle = template(named: Brand.Symbol.menuBarIdle)
    static let listening = template(named: Brand.Symbol.menuBarListening)
    static let writing = template(named: Brand.Symbol.menuBarWriting)
    static let paused = template(named: Brand.Symbol.menuBarPaused)
    static let recording = template(named: Brand.Symbol.menuBarRecording)

    // ADR 0010 D55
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
