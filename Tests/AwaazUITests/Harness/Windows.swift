import AppKit
import Testing

// ADR 0013 D415
@MainActor
enum Windows {
    private static var made: [HarnessWindow] = []

    static func plain(size: CGSize = CGSize(width: 200, height: 100)) -> NSWindow {
        track(
            HarnessWindow(
                contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                backing: .buffered, defer: true))
    }

    static func key(size: CGSize = CGSize(width: 200, height: 100)) -> NSWindow {
        track(
            HarnessKeyWindow(
                contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                backing: .buffered, defer: true))
    }

    static func active(_ frame: CGRect) -> ActiveWindow {
        track(
            ActiveWindow(
                contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true))
    }

    private static func track<Window: HarnessWindow>(_ window: Window) -> Window {
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        made.append(window)
        return window
    }

    static func closeLeftOpen() -> [String] {
        let open = made.filter { !$0.isClosed }
        for window in open {
            window.contentView = nil
            window.close()
        }
        made.removeAll()
        return open.map { "\(type(of: $0)) of \($0.frame.size)" }
    }
}

class HarnessWindow: NSWindow {
    private(set) var isClosed = false

    override func close() {
        isClosed = true
        super.close()
    }
}

final class HarnessKeyWindow: HarnessWindow {
    override var isKeyWindow: Bool { true }
}

// ADR 0013 D272
final class ActiveWindow: HarnessWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // ADR 0013 D273
    func drawAsKey() {
        becomeKey()
        becomeMain()
    }
}

// ADR 0013 D415
nonisolated struct ClosesItsWindows: SuiteTrait, TestTrait, TestScoping {
    nonisolated struct LeftOpen: Error, CustomStringConvertible {
        let windows: [String]

        var description: String {
            "the test left \(windows.count) window(s) open, which the harness then closed: "
                + windows.joined(separator: ", ")
                + "; close each window a test makes, as Offscreen.host does"
        }
    }

    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    @concurrent func provideScope(
        for test: Test, testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        var failure: (any Error)?
        do {
            try await function()
        } catch {
            failure = error
        }
        let open = await Windows.closeLeftOpen()
        if let failure { throw failure }
        if !open.isEmpty { throw LeftOpen(windows: open) }
    }
}

extension Trait where Self == ClosesItsWindows {
    static var closesItsWindows: Self { Self() }
}
