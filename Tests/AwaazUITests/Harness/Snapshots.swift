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
            assertImage(
                image, named: "\(name)-\(appearance.rawValue)", fileID: fileID,
                filePath: filePath, testName: testName, line: line, column: column)
        }
    }

    // ADR 0013 D426
    nonisolated static let compared = Runner.isGitHub

    // ADR 0013 D425
    nonisolated static var recordAgain: String {
        let environment = ProcessInfo.processInfo.environment
        let branch =
            [environment["GITHUB_HEAD_REF"], environment["GITHUB_REF_NAME"]]
            .compactMap { $0 }.first { !$0.isEmpty } ?? "<branch>"
        return """
            The references are drawn on GitHub's xcode-27 runner. If the change is meant, or the \
            runner's image now draws differently, record them again there: \
            gh workflow run CI --ref \(branch) -f record_snapshots=true, then \
            script/snapshot-pull.sh <run-id>, look at every sheet it prints, and commit \
            Tests/AwaazUITests/__Snapshots__.
            """
    }

    static func assertImage(
        _ image: @autoclosure () -> NSImage, named name: String, fileID: StaticString = #fileID,
        filePath: StaticString = #filePath, testName: String = #function, line: UInt = #line,
        column: UInt = #column
    ) {
        let drawn = image()
        guard compared else { return }
        let failure = verifySnapshot(
            of: drawn, as: .image(precision: precision, perceptualPrecision: perceptualPrecision),
            named: name, fileID: fileID, file: filePath, testName: testName, line: line,
            column: column)
        guard let failure else { return }
        Issue.record(
            Comment(rawValue: failure + "\n\n" + recordAgain),
            sourceLocation: SourceLocation(
                fileID: "\(fileID)", filePath: "\(filePath)", line: Int(line), column: Int(column)))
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
