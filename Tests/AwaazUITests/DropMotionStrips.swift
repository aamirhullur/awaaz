import AppKit
import QuartzCore
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D385
@MainActor @Suite("Drop motion strips") struct DropMotionStrips {
    static let stage = CGSize(width: 420, height: 112)
    static let bar: CGFloat = 24
    static let step = 0.02
    static let span = 0.30
    static let shift: CGFloat = 37

    struct Pose {
        var x: CGFloat
        var lift: CGFloat
        var opacity: Double
    }

    static func curve(_ function: CAMediaTimingFunction, _ x: Double) -> Double {
        var points = [Float](repeating: 0, count: 2)
        var control: [(Double, Double)] = []
        for index in 1...2 {
            points.withUnsafeMutableBufferPointer {
                function.getControlPoint(at: index, values: $0.baseAddress!)
            }
            control.append((Double(points[0]), Double(points[1])))
        }
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        var low = 0.0
        var high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if bezier(mid, control[0].0, control[1].0) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, control[0].1, control[1].1)
    }

    static func progress(_ elapsed: Double, over seconds: Double) -> Double {
        curve(Brand.Meeting.settle, min(max(elapsed / seconds, 0), 1))
    }

    static func drop(at elapsed: Double, turningAt turn: Double? = nil) -> Pose {
        let drop = Brand.Meeting.dropSeconds
        let opacity = curve(
            CAMediaTimingFunction(name: .easeOut),
            min(elapsed / Brand.Meeting.fadeInSeconds, 1))
        let rise = Double(Brand.Meeting.dropRise)
        guard let turn, elapsed > turn else {
            return Pose(x: 0, lift: rise * (1 - progress(elapsed, over: drop)), opacity: opacity)
        }
        let from = rise * (1 - progress(turn, over: drop))
        let moved = curve(Brand.Meeting.turn, min((elapsed - turn) / (drop - turn), 1))
        return Pose(x: Double(shift) * moved, lift: from * (1 - moved), opacity: opacity)
    }

    static func frames(
        _ appearance: Offscreen.Appearance, pose: (Double) -> Pose,
        @ViewBuilder content: () -> some View
    ) -> [Offscreen.Frame] {
        let card = AnyView(content())
        return stride(from: 0.0, through: span, by: step).compactMap { elapsed in
            let pose = pose(elapsed)
            let image = Offscreen.image(
                Stage(card: card, pose: pose), size: .fixed(stage), appearance: appearance)
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil).map {
                Offscreen.Frame(elapsed: .seconds(elapsed), image: $0)
            }
        }
    }

    static let saved = SavedCard(saved: SavedMeeting(id: UUID(), duration: 46 * 60, marks: 3)) {}

    @Test func theCardDropsFromTheItemAndRestsUnderIt() throws {
        for appearance in Offscreen.Appearance.allCases {
            let frames = Self.frames(appearance, pose: { Self.drop(at: $0) }) {
                Self.saved.meetingSurface(radius: Brand.Meeting.radius)
            }
            try Offscreen.writeStrip(frames, named: "saved-card-drop-\(appearance.rawValue)")
            #expect(abs(Self.drop(at: Self.span).lift) < 0.001)
            #expect(abs(Self.drop(at: 0).lift - Double(Brand.Meeting.dropRise)) < 0.01)
        }
    }

    @Test func aTargetThatMovesMidDropTurnsTheDropAndLandsInTime() throws {
        for appearance in Offscreen.Appearance.allCases {
            let frames = Self.frames(appearance, pose: { Self.drop(at: $0, turningAt: 0.08) }) {
                Self.saved.meetingSurface(radius: Brand.Meeting.radius)
            }
            try Offscreen.writeStrip(frames, named: "saved-card-turn-\(appearance.rawValue)")
        }
        let landed = Self.drop(at: Brand.Meeting.dropSeconds, turningAt: 0.08)
        #expect(abs(landed.x - Self.shift) < 0.001 && abs(landed.lift) < 0.001)
        var last = Self.drop(at: 0.08, turningAt: 0.08)
        for elapsed in stride(from: 0.1, through: Self.span, by: Self.step) {
            let pose = Self.drop(at: elapsed, turningAt: 0.08)
            #expect(
                pose.x >= last.x && pose.x <= Self.shift + 0.001, "no jump or overshoot sideways")
            #expect(pose.lift <= last.lift + 0.001, "never rises again")
            last = pose
        }
    }

    @Test func theMarkTagDropsTheSameWay() throws {
        for appearance in Offscreen.Appearance.allCases {
            let frames = Self.frames(appearance, pose: { Self.drop(at: $0) }) {
                MeetingMarkTag(minute: 12).meetingSurface(radius: Brand.Meeting.tagRadius)
            }
            try Offscreen.writeStrip(frames, named: "mark-tag-drop-\(appearance.rawValue)")
        }
    }
}

private struct Stage: View {
    let card: AnyView
    let pose: DropMotionStrips.Pose

    var body: some View {
        VStack(alignment: .trailing, spacing: Brand.Meeting.hangGap) {
            HStack(spacing: 10) {
                Image(systemName: "wifi")
                Image(systemName: "waveform")
                    .padding(.horizontal, 6)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                Image(systemName: "battery.75percent")
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, maxHeight: DropMotionStrips.bar, alignment: .trailing)
            .padding(.horizontal, 10)
            .background(.bar)
            card
                .fixedSize()
                .offset(x: pose.x, y: -pose.lift)
                .opacity(pose.opacity)
                .padding(.trailing, 10 + DropMotionStrips.shift)
            Spacer(minLength: 0)
        }
    }
}
