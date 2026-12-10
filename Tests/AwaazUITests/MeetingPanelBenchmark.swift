import AppKit
import AwaazMeetings
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D384
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct MeetingPanelBenchmark {
        @Test(arguments: [30, 500, 3000]) func aLongCall(lines count: Int) throws {
            let start = Self.footprint()
            let model = BenchLines(MeetingLive.manyExcerpt(count))
            let kept = Self.footprint()
            let opened = Self.instructions()
            try Offscreen.host(
                BenchPanel(model: model), size: .width(Brand.Meeting.width + 24),
                appearance: .dark
            ) { host in
                print("BENCH \(count) lines, open: \(Self.millions(Self.instructions() - opened))")
                let follow = Self.cost {
                    for index in 0..<50 {
                        model.excerpt.add(MeetingLive.lines(from: count + index, count: 1))
                        Self.turn(host)
                    }
                }
                print("BENCH \(count) lines, 50 new lines followed: \(Self.millions(follow))")
                let scroll = try #require(Self.scrollView(in: host))
                let pin = try #require(Self.pin(in: scroll))
                let travel = Self.cost {
                    for _ in 0..<200 {
                        pin.wheeled(by: 120)
                        scroll.scrollWheel(with: Self.wheel(by: 120))
                        Self.turn(host)
                    }
                }
                print("BENCH \(count) lines, 200 wheel steps up: \(Self.millions(travel))")
                print(
                    "BENCH \(count) lines, memory: excerpt \(Self.megabytes(kept - start)), "
                        + "panel open and scrolled \(Self.megabytes(Self.footprint() - start))")
            }
        }

        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }

        private static func pin(in view: NSView) -> OverlayScroller.Pin? {
            if let pin = view as? OverlayScroller.Pin { return pin }
            return view.subviews.lazy.compactMap(pin(in:)).first
        }

        private static func wheel(by points: Int32) -> NSEvent {
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points,
                wheel2: 0, wheel3: 0)
            return event.flatMap(NSEvent.init(cgEvent:)) ?? NSEvent()
        }

        private static func cost(_ body: () -> Void) -> UInt64 {
            let start = instructions()
            body()
            return instructions() - start
        }

        private static func instructions() -> UInt64 {
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            return result == 0 ? info.ri_instructions : 0
        }

        private static func footprint() -> Int64 {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(
                MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
        }

        private static func millions(_ instructions: UInt64) -> String {
            String(format: "%.0f M instructions", Double(instructions) / 1e6)
        }

        private static func megabytes(_ bytes: Int64) -> String {
            String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
    }
}

@Observable
private final class BenchLines {
    var excerpt: MeetingExcerpt

    init(_ excerpt: MeetingExcerpt) {
        self.excerpt = excerpt
    }
}

private struct BenchPanel: View {
    let model: BenchLines

    var body: some View {
        MeetingPanelContent(
            appName: "Parley", appIcon: nil, minute: 90, isPaused: false, excerpt: model.excerpt
        )
        .meetingSurface(radius: Brand.Meeting.radius)
        .padding(12)
    }
}
