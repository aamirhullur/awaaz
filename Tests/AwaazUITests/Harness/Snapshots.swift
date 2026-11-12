import AppKit
import SnapshotTesting
import SwiftUI
import Testing

@testable import Awaaz

/// Compares offscreen renders with the PNGs under `__Snapshots__`, one per test, name and
/// appearance, at 1x. A missing reference is written and the test fails once, so a new screen is
/// looked at before it is kept. To rewrite every reference after a deliberate change, run
/// `SNAPSHOT_TESTING_RECORD=all swift test --filter AwaazUITests` and review what git shows
/// changed with `script/snapshot-review.sh`, which also shows a change under the tolerance.
/// A pixel may drift a little (antialiasing, a font revision); a moved or recoloured element
/// fails.
@MainActor
enum Snapshots {
    /// The window sizes a page is checked at: the size it opens at and the smallest it allows.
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

    /// The share of pixels that must match, and how close a pixel must be to match.
    static let precision: Float = 0.995
    static let perceptualPrecision: Float = 0.98

    /// Renders `view` in light and dark at `size` and compares each with its reference,
    /// `<test>.<name>-<appearance>.png`.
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

    /// The main window around the page `appState.page` names, at both sizes in both
    /// appearances; `prepare` runs before each render, for state a page takes once on its
    /// way in, such as the profile the Apps page opens on.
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
