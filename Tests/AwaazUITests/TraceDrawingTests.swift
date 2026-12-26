import AppKit
import Metal
import QuartzCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D442
    @MainActor
    @Suite("Trace drawing")
    struct TraceDrawing {
        struct Look: Sendable, CustomTestStringConvertible {
            let name: String
            let color: Color
            let appearance: Offscreen.Appearance

            var testDescription: String { name }

            static let all = Offscreen.Appearance.allCases.flatMap { appearance in
                [
                    Look(
                        name: "live-\(appearance)", color: Brand.Color.listening,
                        appearance: appearance),
                    Look(
                        name: "draining-\(appearance)", color: Brand.Color.textTertiary,
                        appearance: appearance),
                    Look(
                        name: "draining-contrast-\(appearance)", color: Brand.Color.textSecondary,
                        appearance: appearance),
                ]
            }
        }

        private struct Clocked: View {
            let points: [LevelHistory.Point]
            let color: Color
            let width: CGFloat

            var body: some View {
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

        @Test(arguments: Look.all, [1, 2])
        func theLayerDrawsTheClocksLine(_ look: Look, scale: Int) throws {
            let released = look.name.hasPrefix("draining")
            let (levels, now) = Self.levels(released: released)
            let moments =
                released ? [0, 0.021, 0.5, 1.63, 4] : [0, 0.004, 0.013, 0.031, 0.05, 0.079, 0.2]
            var frames: [(label: String, image: CGImage)] = []
            var worst = 0
            var strong = 0
            for width in [Brand.Panel.traceSlotMaxWidth, Brand.MiniPill.traceWidth, 17.5] {
                let color = Self.resolved(look.color, look.appearance)
                let film = try #require(Film(size: Self.size, scale: scale))
                film.background = Self.resolved(Brand.Color.surfaceElevated, look.appearance)
                let clock = CACurrentMediaTime()
                film.show(levels, color: color, width: width, at: now, clock: clock)
                for moment in moments {
                    let clocked = Clocked(
                        points: levels.points(at: now.addingTimeInterval(moment), springs: true),
                        color: look.color, width: width)
                    let old = try #require(
                        Offscreen.host(
                            clocked, size: .fixed(Self.size), appearance: look.appearance
                        ) {
                            Offscreen.draw($0, scale: scale)
                                .cgImage(forProposedRect: nil, context: nil, hints: nil)
                        })
                    let new = try #require(film.frame(at: clock + moment))
                    let (peak, count) = Self.apart(Sheet.Pixels(old), Sheet.Pixels(new))
                    worst = max(worst, peak)
                    strong = max(strong, count)
                    let label = "\(Int(moment * 1000)) ms w\(width)"
                    frames += [("clock \(label)", old), ("layer \(peak)/\(count)", new)]
                }
            }
            if let sheet = Sheet.strip(
                title: "trace \(look.name) \(scale)x", frames: frames, scale: 8 / scale)
            {
                try Offscreen.write(sheet, named: "trace-\(look.name)-\(scale)x")
            }
            print("trace drawing \(look.name) \(scale)x: peak \(worst), over 16: \(strong) px")
            #expect(worst <= 24)
        }

        private static func apart(_ one: Sheet.Pixels, _ two: Sheet.Pixels) -> (Int, Int) {
            guard one.bytes.count == two.bytes.count else { return (255, one.bytes.count) }
            let gaps = zip(one.bytes, two.bytes).map { abs(Int($0) - Int($1)) }
            return (gaps.max() ?? 0, gaps.filter { $0 > 16 }.count)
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
                root.isGeometryFlipped = true
                root.anchorPoint = .zero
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
                view.show(levels, color: color, springs: true, at: now, clock: clock)
                for layer in view.layer?.sublayers ?? [] {
                    layer.position.x += 4
                    layer.position.y += 4
                    for line in layer.sublayers ?? [] { line.contentsScale = CGFloat(scale) }
                    root.addSublayer(layer)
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
