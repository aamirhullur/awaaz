import AppKit
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0013 D276
@MainActor
enum Snapshots {
    enum WindowSize: String, CaseIterable, Sendable {
        case standard
        case minimum

        var size: CGSize {
            switch self {
            case .standard: Brand.Window.mainDefaultSize
            case .minimum: Brand.Window.mainMinimumSize
            }
        }
    }

    // ADR 0013 D413
    static let folder = Offscreen.packageRoot.appending(
        path: ".build/ui-captures", directoryHint: .isDirectory)

    static func captureScreens<V: View>(
        _ view: @autoclosure () -> V, size: Offscreen.Size, named name: String,
        appearances: [Offscreen.Appearance] = Offscreen.Appearance.allCases,
        filePath: StaticString = #filePath, testName: String = #function,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for appearance in appearances {
            let image = Offscreen.image(view(), size: size, appearance: appearance)
            capture(
                image, named: "\(name)-\(appearance.rawValue)", filePath: filePath,
                testName: testName, sourceLocation: sourceLocation)
        }
    }

    static func capture(
        _ image: NSImage, named name: String,
        filePath: StaticString = #filePath, testName: String = #function,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let suite = URL(fileURLWithPath: "\(filePath)").deletingPathExtension().lastPathComponent
        let directory = folder.appendingPathComponent(suite, isDirectory: true)
        let url = directory.appendingPathComponent(
            "\(pathComponent(testName)).\(pathComponent(name)).png")
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Issue.record(
                "\(url.lastPathComponent): the render has no bitmap to capture",
                sourceLocation: sourceLocation)
            return
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        bitmap.size = image.size
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            Issue.record(
                "\(url.lastPathComponent): the render did not encode as PNG",
                sourceLocation: sourceLocation)
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            try png.write(to: url)
        } catch {
            Issue.record("\(url.lastPathComponent): \(error)", sourceLocation: sourceLocation)
        }
    }

    static func pathComponent(_ text: String) -> String {
        text.replacingOccurrences(of: "\\W+", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "^-|-$", with: "", options: .regularExpression)
    }

    // ADR 0013 D277
    static func captureWindow(
        _ world: UIWorld, named name: String, prepare: () -> Void = {},
        filePath: StaticString = #filePath, testName: String = #function,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for size in WindowSize.allCases {
            for appearance in Offscreen.Appearance.allCases {
                prepare()
                captureScreens(
                    world.environment(MainWindow()),
                    size: .fixed(size.size), named: "\(name)-\(size.rawValue)",
                    appearances: [appearance], filePath: filePath, testName: testName,
                    sourceLocation: sourceLocation)
            }
        }
    }
}
