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

    static func assertScreens<V: View>(
        _ view: @autoclosure () -> V, size: Offscreen.Size, named name: String,
        appearances: [Offscreen.Appearance] = Offscreen.Appearance.allCases,
        fileID: StaticString = #fileID, filePath: StaticString = #filePath,
        testName: String = #function, line: UInt = #line, column: UInt = #column
    ) {
        for appearance in appearances {
            let image = Offscreen.image(view(), size: size, appearance: appearance)
            assertSnapshot(
                of: image,
                as: .image(precision: precision, perceptualPrecision: perceptualPrecision),
                named: "\(name)-\(appearance.rawValue)", fileID: fileID, file: filePath,
                testName: testName, line: line, column: column)
        }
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
