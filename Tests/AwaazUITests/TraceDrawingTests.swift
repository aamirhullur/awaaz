import AppKit
import Metal
import Observation
import QuartzCore
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D442
    @MainActor
    @Suite("Trace drawing")
    struct TraceDrawing {
        enum Look: String, CaseIterable, Sendable, CustomTestStringConvertible {
            case live
            case draining
            case drainingContrast

            var testDescription: String { rawValue }
        }

        private static func color(_ look: Look) -> Color {
            switch look {
            case .live: Brand.Color.listening
            case .draining: Brand.Color.textTertiary
            case .drainingContrast: Brand.Color.textSecondary
            }
        }

        @Observable
        final class Drawn {
            var points: [LevelHistory.Point] = []
        }

        private struct Clocked: View {
            let drawn: Drawn
            let color: Color
            let width: CGFloat

            var body: some View {
                let points = drawn.points
                Canvas { context, size in
                    context.clip(
                        to: Path(CGRect(x: 0, y: -1, width: size.width, height: size.height + 2)))
                    context.stroke(
                        TracePath.trace(points, in: size), with: .color(color),
                        style: StrokeStyle(
                            lineWidth: Brand.Panel.traceStroke, lineCap: .round, lineJoin: .round))
                }
                .frame(width: width, height: Brand.Panel.traceHeight)
                .padding(4)
                .frame(width: 48, height: 20, alignment: .leading)
                .background(Brand.Color.surfaceElevated)
            }
        }

        private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private static let size = CGSize(width: 48, height: 20)

        private static func levels(released: Bool) -> (LevelHistory, Date) {
            var levels = LevelHistory()
            var now = start
            for index in 0..<60 {
                now = start.addingTimeInterval(Double(index) * 0.08)
                levels.push([0.17 + 0.8 * abs(sin(Double(index) * 1.7))], at: now)
            }
            if released { levels.release(at: now) }
            return (levels, now)
        }

        @Test(arguments: Look.allCases, [1, 2])
        func theLayerDrawsTheClocksLine(_ look: Look, scale: Int) throws {
            let released = look != .live
            let (levels, now) = Self.levels(released: released)
            let moments =
                released ? [0, 0.021, 0.5, 1.63, 4] : [0, 0.004, 0.013, 0.031, 0.05, 0.079, 0.2]
            for appearance in Offscreen.Appearance.allCases {
                var frames: [(label: String, image: CGImage)] = []
                var worst = Gap()
                for width in [Brand.Panel.traceSlotMaxWidth, Brand.MiniPill.traceWidth, 18] {
                    let film = try #require(Film(size: Self.size, scale: scale))
                    film.background = Self.resolved(Brand.Color.surfaceElevated, appearance)
                    let clock = CACurrentMediaTime()
                    film.show(
                        levels, color: Self.resolved(Self.color(look), appearance), width: width,
                        at: now, clock: clock)
                    let drawn = Drawn()
                    let clocked = Clocked(drawn: drawn, color: Self.color(look), width: width)
                    let olds = Offscreen.host(
                        clocked, size: .fixed(Self.size), appearance: appearance
                    ) { host in
                        moments.map { moment in
                            drawn.points = levels.points(
                                at: now.addingTimeInterval(moment), springs: true)
                            RunLoop.main.run(until: Date())
                            host.layoutSubtreeIfNeeded()
                            return Offscreen.draw(host, scale: scale)
                                .cgImage(forProposedRect: nil, context: nil, hints: nil)
                        }
                    }
                    for (moment, image) in zip(moments, olds) {
                        let old = try #require(image)
                        let new = try #require(
                            film.frame(at: clock + moment + TraceLineView.handOver))
                        let gap = Self.gap(old, new)
                        worst.pixel = max(worst.pixel, gap.pixel)
                        worst.ink = max(worst.ink, gap.ink)
                        worst.center = max(worst.center, gap.center)
                        frames += [
                            ("clock \(Int(moment * 1000)) ms w\(width)", old),
                            ("layer \(gap.label)", new),
                        ]
                    }
                }
                let name = "trace-\(look)-\(appearance)-\(scale)x"
                if let sheet = Sheet.strip(title: name, frames: frames, scale: 8 / scale) {
                    try Offscreen.write(sheet, named: name)
                }
                print("trace drawing \(name): \(worst.label)")
                #expect(worst.center <= (scale == 1 ? 0.25 : 0.15), "\(name)")
                #expect(worst.ink <= 0.04, "\(name)")
                #expect(worst.pixel <= 48, "\(name)")
            }
        }

        @Test(arguments: [true, false])
        func theLevelIsSaidInPercent(isRunning: Bool) throws {
            for (height, percent) in [(LevelHistory.silence, 0), (0.5, 40), (1, 100)] {
                let view = TraceView(
                    levels: LevelHistory(settled: [1, 0.2, height]),
                    style: isRunning ? .live : .resting,
                    slotWidth: 40,
                    isRunning: isRunning)
                let said = try view.inspect().find { (try? $0.accessibilityLabel()) != nil }
                #expect(try said.accessibilityLabel().string() == "Microphone level")
                #expect(try said.accessibilityValue().string() == "\(percent) percent")
            }
            #expect(!TraceLineView(frame: .zero).isAccessibilityElement())
        }

        @Test func aPathThatComesLateMovesTheSame() throws {
            let onTime = try Self.take(late: 0)
            let late = try Self.take(late: TraceLineView.handOver - 0.001)
            let tooLate = try Self.take(late: TraceLineView.handOver + 0.03)
            #expect(Self.farthest(onTime, late) <= 2)
            #expect(Self.farthest(onTime, tooLate) > 16, "the check sees a line that waits")
            #expect(Set(onTime.map(\.bytes)).count > onTime.count * 9 / 10, "the line moves")
        }

        @Test(arguments: [0, 1])
        func aNewTakeShowsNothingOfTheLast(_ pushed: Int) throws {
            var fresh = LevelHistory()
            let (last, released) = Self.levels(released: true)
            let now = released.addingTimeInterval(5)
            fresh.push(Array(repeating: 0.6, count: pushed), at: now)
            func film(after last: LevelHistory?) throws -> [Sheet.Pixels] {
                let film = try #require(Film(size: Self.size, scale: 2))
                film.background = Self.resolved(Brand.Color.surfaceElevated, .light)
                let clock = CACurrentMediaTime()
                if let last {
                    film.show(
                        last, color: Self.resolved(Brand.Color.textTertiary, .light), width: 40,
                        at: released, clock: clock - 5)
                    _ = film.frame(at: clock - 0.01)
                }
                film.show(
                    fresh, color: Self.resolved(Brand.Color.listening, .light), width: 40,
                    at: now, clock: clock)
                return try [0.001, 0.017, 0.033, 0.05, 0.2].map {
                    Sheet.Pixels(try #require(film.frame(at: clock + $0)))
                }
            }
            #expect(try Self.farthest(film(after: nil), film(after: last)) <= 2)
        }

        private static func take(late: Double) throws -> [Sheet.Pixels] {
            let film = try #require(Film(size: size, scale: 2))
            film.background = resolved(Brand.Color.surfaceElevated, .light)
            let clock = CACurrentMediaTime()
            var levels = LevelHistory()
            var arrivals: [(at: Double, height: Double)] = (0..<16).map { index in
                let jitter: Double = index % 3 == 1 ? 0.012 : 0
                let height: Double = 0.17 + 0.8 * abs(sin(Double(index) * 0.9))
                return (at: Double(index) * 0.08 + jitter, height: height)
            }
            var frames: [Sheet.Pixels] = []
            for moment in stride(from: 0.1, to: 1.2, by: 1.0 / 60) {
                while let next = arrivals.first, next.at + late <= moment {
                    arrivals.removeFirst()
                    let now = start.addingTimeInterval(next.at)
                    levels.push([next.height], at: now)
                    film.show(
                        levels, color: resolved(Brand.Color.listening, .light), width: 40,
                        at: now, clock: clock + next.at)
                }
                frames.append(Sheet.Pixels(try #require(film.frame(at: clock + moment))))
            }
            return frames
        }

        private static func farthest(_ one: [Sheet.Pixels], _ two: [Sheet.Pixels]) -> Int {
            var farthest = 0
            for (one, two) in zip(one, two) {
                for index in one.bytes.indices {
                    farthest = max(farthest, abs(Int(one.bytes[index]) - Int(two.bytes[index])))
                }
            }
            return farthest
        }

        @Test(arguments: [4, 11.3, 17.5, 23.75, 40], [0, 0.3, 0.5, 0.75])
        func theLineKeepsItsPlaceInAWideningSlot(_ width: Double, at x: Double) throws {
            let levels = LevelHistory(
                settled: (0..<60).map { 0.17 + 0.8 * abs(sin(Double($0) * 0.3)) })
            func ink(isRunning: Bool) throws -> Ink {
                let trace = TraceView(
                    levels: levels, style: .live, slotWidth: width, isRunning: isRunning
                )
                .padding(.leading, x)
                .frame(width: 48, height: 20, alignment: .leading)
                .background(Brand.Color.surfaceElevated)
                let image = try #require(
                    Offscreen.host(trace, size: .fixed(Self.size), appearance: .light) {
                        Offscreen.draw($0).cgImage(forProposedRect: nil, context: nil, hints: nil)
                    })
                return Ink(Sheet.Pixels(image))
            }
            let (old, new) = try (ink(isRunning: false), ink(isRunning: true))
            print("trace slot \(width) at \(x): old \(old) new \(new)")
            #expect(old.total > 0)
            let changed = old.columns.indices.filter { old.columns[$0] != new.columns[$0] }
            let left = old.columns.firstIndex { $0 > 0 } ?? 0
            #expect(changed.allSatisfy { abs($0 - left) <= 1 }, "columns \(changed)")
            #expect(changed.count <= 1, "columns \(changed)")
        }

        private struct Ink: CustomStringConvertible {
            var total = 0.0
            var columns: [Int] = []

            init(_ image: Sheet.Pixels) {
                for x in 0..<image.width {
                    let column = (0..<image.height).reduce(0.0) { sum, y in
                        let pixel = image.pixel(x, y)
                        return sum + max(0, Double(pixel.0) - Double(pixel.2))
                    }
                    columns.append(Int(column))
                    total += column
                }
            }

            var description: String {
                "\(Int(total)) \(columns)"
            }
        }

        private struct Gap {
            var pixel = 0
            var ink = 0.0
            var center = 0.0

            var label: String {
                String(format: "pixel %d ink %.3f center %.2f pt", pixel, ink, center)
            }
        }

        private static func gap(_ old: CGImage, _ new: CGImage) -> Gap {
            let (one, two) = (Sheet.Pixels(old), Sheet.Pixels(new))
            guard one.bytes.count == two.bytes.count else {
                return Gap(pixel: 255, ink: 1, center: .infinity)
            }
            let scale = Double(one.width) / size.width
            func ink(_ image: Sheet.Pixels, _ x: Int, _ y: Int) -> Double {
                (0..<3).reduce(0) {
                    let at = (y * image.width + x) * 4 + $1
                    return $0 + abs(Double(image.bytes[at]) - Double(image.bytes[$1]))
                }
            }
            var gap = Gap(
                pixel: zip(one.bytes, two.bytes).map { abs(Int($0) - Int($1)) }.max() ?? 0)
            var totals = (0.0, 0.0)
            for x in 0..<one.width {
                var sums = (0.0, 0.0)
                var means = (0.0, 0.0)
                for y in 0..<one.height {
                    let (a, b) = (ink(one, x, y), ink(two, x, y))
                    sums = (sums.0 + a, sums.1 + b)
                    means = (means.0 + a * Double(y), means.1 + b * Double(y))
                }
                totals = (totals.0 + sums.0, totals.1 + sums.1)
                guard sums.0 > 200, sums.1 > 200 else { continue }
                gap.center = max(
                    gap.center, abs(means.0 / sums.0 - means.1 / sums.1) / scale)
            }
            gap.ink = abs(totals.0 - totals.1) / max(totals.0, 1)
            return gap
        }

        private static func resolved(
            _ color: Color, _ appearance: Offscreen.Appearance
        ) -> CGColor {
            var environment = EnvironmentValues()
            environment.colorScheme = appearance.colorScheme
            return color.resolve(in: environment).cgColor
        }

        // ADR 0011 D442
        private final class Film {
            private let root = CALayer()
            private let slot = CALayer()
            private let view = TraceLineView(frame: .zero)
            private let texture: any MTLTexture
            private let queue: any MTLCommandQueue
            private let renderer: CARenderer
            private let scale: Int

            var background: CGColor? {
                get { root.backgroundColor }
                set { root.backgroundColor = newValue }
            }

            init?(size: CGSize, scale: Int) {
                let form = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: Int(size.width) * scale,
                    height: Int(size.height) * scale, mipmapped: false)
                form.usage = [.renderTarget, .shaderRead]
                form.storageMode = .shared
                guard let device = MTLCreateSystemDefaultDevice(),
                    let texture = device.makeTexture(descriptor: form),
                    let queue = device.makeCommandQueue(),
                    let space = CGColorSpace(name: CGColorSpace.sRGB)
                else { return nil }
                self.scale = scale
                self.texture = texture
                self.queue = queue
                renderer = CARenderer(
                    mtlTexture: texture,
                    options: [
                        kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue,
                    ])
                root.anchorPoint = .zero
                slot.position = CGPoint(x: 4, y: 4)
                root.addSublayer(slot)
                root.bounds = CGRect(origin: .zero, size: size)
                root.transform = CATransform3DMakeScale(CGFloat(scale), CGFloat(scale), 1)
                renderer.layer = root
                renderer.bounds = CGRect(
                    x: 0, y: 0, width: texture.width, height: texture.height)
            }

            func show(
                _ levels: LevelHistory, color: CGColor, width: CGFloat, at now: Date,
                clock: CFTimeInterval
            ) {
                view.setFrameSize(CGSize(width: width, height: Brand.Panel.traceHeight))
                view.scale = CGFloat(scale)
                view.slotWidth = width
                view.show(levels, color: color, springs: true, at: now, clock: clock)
                for layer in view.layer?.sublayers ?? [] {
                    slot.addSublayer(layer)
                }
                CATransaction.flush()
            }

            func frame(at time: CFTimeInterval) -> CGImage? {
                renderer.beginFrame(atTime: time, timeStamp: nil)
                renderer.addUpdate(renderer.bounds)
                renderer.render()
                renderer.endFrame()
                guard let done = queue.makeCommandBuffer() else { return nil }
                done.commit()
                done.waitUntilCompleted()
                let row = texture.width * 4
                var bytes = [UInt8](repeating: 0, count: row * texture.height)
                texture.getBytes(
                    &bytes, bytesPerRow: row,
                    from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
                guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                    let space = CGColorSpace(name: CGColorSpace.sRGB)
                else { return nil }
                return CGImage(
                    width: texture.width, height: texture.height, bitsPerComponent: 8,
                    bitsPerPixel: 32, bytesPerRow: row, space: space,
                    bitmapInfo: CGBitmapInfo(
                        rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                            | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false,
                    intent: .defaultIntent)
            }
        }
    }
}
