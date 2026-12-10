import AppKit
import SnapshotTesting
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

    static let precision: Float = 0.995
    static let perceptualPrecision: Float = 0.98

    // ADR 0013 D413
    static let captureFolder = ProcessInfo.processInfo.environment["AWAAZ_SNAPSHOT_CAPTURE"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }

    static func assertScreens<V: View>(
        _ view: @autoclosure () -> V, size: Offscreen.Size, named name: String,
        appearances: [Offscreen.Appearance] = Offscreen.Appearance.allCases,
        fileID: StaticString = #fileID, filePath: StaticString = #filePath,
        testName: String = #function, line: UInt = #line, column: UInt = #column
    ) {
        for appearance in appearances {
            let image = Offscreen.image(view(), size: size, appearance: appearance)
            assertImage(
                image, named: "\(name)-\(appearance.rawValue)", fileID: fileID,
                filePath: filePath, testName: testName, line: line, column: column)
        }
    }

    static func assertImage(
        _ image: NSImage, named name: String,
        fileID: StaticString = #fileID, filePath: StaticString = #filePath,
        testName: String = #function, line: UInt = #line, column: UInt = #column
    ) {
        guard let folder = captureFolder else {
            assertSnapshot(
                of: image,
                as: .image(precision: precision, perceptualPrecision: perceptualPrecision),
                named: name, fileID: fileID, file: filePath,
                testName: testName, line: line, column: column)
            return
        }
        let suite = URL(fileURLWithPath: "\(filePath)").deletingPathExtension().lastPathComponent
        let directory = folder.appendingPathComponent(suite, isDirectory: true)
        let url = directory.appendingPathComponent(
            "\(pathComponent(testName)).\(pathComponent(name)).png")
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Issue.record("\(url.lastPathComponent): the render has no bitmap to capture")
            return
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        bitmap.size = image.size
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            Issue.record("\(url.lastPathComponent): the render did not encode as PNG")
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            try png.write(to: url)
            print("captured \(url.path) in place of comparing it with its reference")
        } catch {
            Issue.record("\(url.lastPathComponent): \(error)")
        }
    }

    static func pathComponent(_ text: String) -> String {
        text.replacingOccurrences(of: "\\W+", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "^-|-$", with: "", options: .regularExpression)
    }

    // ADR 0013 D277
    static func assertWindow(
        _ world: UIWorld, named name: String, prepare: () -> Void = {},
        fileID: StaticString = #fileID,
        filePath: StaticString = #filePath, testName: String = #function, line: UInt = #line,
        column: UInt = #column
    ) {
        for size in WindowSize.allCases {
            for appearance in Offscreen.Appearance.allCases {
                prepare()
                assertScreens(
                    world.environment(MainWindow()),
                    size: .fixed(size.size), named: "\(name)-\(size.rawValue)",
                    appearances: [appearance], fileID: fileID, filePath: filePath,
                    testName: testName, line: line, column: column)
            }
        }
    }
}
