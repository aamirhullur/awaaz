import AppKit
import Metal
import QuartzCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Trace edges")
    struct TraceEdges {
        private struct Setting {
            let name: String
            var width: CGFloat = 1.5
            var contents: CGFloat?
            var raster: CGFloat?
            var alpha: Float = 1
        }

        private struct Still: View {
            let points: [LevelHistory.Point]

            var body: some View {
                Canvas { context, size in
                    context.clip(
                        to: Path(CGRect(x: 0, y: -1, width: size.width, height: size.height + 2)))
                    context.stroke(
                        TracePath.trace(points, in: size), with: .color(Brand.Color.listening),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 40, height: 12)
                .padding(4)
                .background(Brand.Color.surfaceElevated)
            }
        }

        private static func color(_ color: Color) -> CGColor {
            var environment = EnvironmentValues()
            environment.colorScheme = .light
            return color.resolve(in: environment).cgColor
        }

        private static func layered(
            _ points: [LevelHistory.Point], _ setting: Setting, scale: Int
        ) -> Sheet.Pixels? {
            let size = CGSize(width: 48, height: 20)
            let form = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: 48 * scale, height: 20 * scale, mipmapped: false)
            form.usage = [.renderTarget, .shaderRead]
            form.storageMode = .shared
            guard let device = MTLCreateSystemDefaultDevice(),
                let texture = device.makeTexture(descriptor: form),
                let queue = device.makeCommandQueue(),
                let space = CGColorSpace(name: CGColorSpace.sRGB)
            else { return nil }
            let renderer = CARenderer(
                mtlTexture: texture,
                options: [
                    kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue,
                ])
            let root = CALayer()
            root.anchorPoint = .zero
            root.bounds = CGRect(origin: .zero, size: size)
            root.transform = CATransform3DMakeScale(CGFloat(scale), CGFloat(scale), 1)
            root.backgroundColor = color(Brand.Color.surfaceElevated)
            let clip = CALayer()
            clip.anchorPoint = .zero
            clip.masksToBounds = true
            clip.frame = CGRect(x: 4, y: 3, width: 40, height: 14)
            let line = CAShapeLayer()
            line.anchorPoint = .zero
            line.frame = CGRect(x: 0, y: 1, width: 40, height: 12)
            line.fillColor = nil
            line.lineCap = .round
            line.lineJoin = .round
            line.lineWidth = setting.width
            line.opacity = setting.alpha
            line.strokeColor = color(Brand.Color.listening)
            line.contentsScale = setting.contents ?? CGFloat(scale)
            if let raster = setting.raster {
                line.shouldRasterize = true
                line.rasterizationScale = raster
            }
            line.path = TracePath.trace(points, in: CGSize(width: 40, height: 12)).cgPath
            clip.addSublayer(line)
            root.addSublayer(clip)
            renderer.layer = root
            renderer.bounds = CGRect(x: 0, y: 0, width: texture.width, height: texture.height)
            CATransaction.flush()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            guard let done = queue.makeCommandBuffer() else { return nil }
            done.commit()
            done.waitUntilCompleted()
            var pixels = Sheet.Pixels(width: texture.width, height: texture.height)
            let row = texture.width * 4
            texture.getBytes(
                &pixels.bytes, bytesPerRow: row,
                from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            for index in stride(from: 0, to: pixels.bytes.count, by: 4) {
                pixels.bytes.swapAt(index, index + 2)
            }
            return pixels
        }

        @Test func measure() throws {
            let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
            var settings = [
                Setting(name: "as shipped"),
                Setting(name: "contents 1", contents: 1),
                Setting(name: "contents 2", contents: 2),
                Setting(name: "contents 4", contents: 4),
                Setting(name: "raster 1", raster: 1),
                Setting(name: "raster 2", raster: 2),
                Setting(name: "raster 4", raster: 4),
                Setting(name: "alpha 0.95", alpha: 0.95),
            ]
            for width in [1.25, 1.3, 1.35, 1.4, 1.45] {
                settings.append(Setting(name: "line \(width)", width: width))
            }
            let shapes: [(String, (Int) -> Double)] = [
                ("dense", { 0.17 + 0.8 * abs(sin(Double($0) * 1.7)) }),
                ("speech", { 0.17 + 0.6 * abs(sin(Double($0) * 0.5) * sin(Double($0) * 0.13)) }),
                ("silence", { _ in LevelHistory.silence }),
            ]
            for scale in [1, 2] {
                for (shape, height) in shapes {
                    var levels = LevelHistory()
                    for index in 0..<60 {
                        levels.push(
                            [height(index)], at: start.addingTimeInterval(Double(index) * 0.08))
                    }
                    let moments = [0, 0.011, 0.023, 0.037, 0.052, 0.068].map {
                        levels.points(at: start.addingTimeInterval(59 * 0.08 + $0), springs: true)
                    }
                    let old = try moments.map { points in
                        Sheet.Pixels(
                            try #require(
                                Offscreen.host(
                                    Still(points: points),
                                    size: .fixed(CGSize(width: 48, height: 20)), appearance: .light
                                ) {
                                    Offscreen.draw($0, scale: scale)
                                        .cgImage(forProposedRect: nil, context: nil, hints: nil)
                                }))
                    }
                    for setting in settings {
                        var (mean, peak, inkOld, inkNew) = (0.0, 0, 0.0, 0.0)
                        for (points, one) in zip(moments, old) {
                            let two = try #require(
                                Self.layered(points, setting, scale: scale))
                            for index in one.bytes.indices where index % 4 != 3 {
                                let gap = abs(Int(one.bytes[index]) - Int(two.bytes[index]))
                                mean += Double(gap)
                                peak = max(peak, gap)
                                inkOld += abs(
                                    Double(one.bytes[index]) - Double(one.bytes[index % 4]))
                                inkNew += abs(
                                    Double(two.bytes[index]) - Double(two.bytes[index % 4]))
                            }
                        }
                        print(
                            "EDGE \(scale)x \(shape) | \(setting.name) | total gap \(Int(mean / 6)), "
                                + "peak \(peak), ink \(String(format: "%.3f", inkNew / inkOld))")
                    }
                }
            }
        }
    }
}
