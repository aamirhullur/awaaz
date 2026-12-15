import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D401
    @MainActor
    @Suite("Pill edges")
    struct PillEdges {
        enum Sweep: String, CaseIterable, Sendable, CustomTestStringConvertible {
            case widening
            case growingTaller

            var testDescription: String { rawValue }
        }

        private static let scale = 2
        private static let step: CGFloat = 0.1
        private static let steps = 80
        private static let window = CGSize(
            width: Brand.Panel.cardWidth + 2 * PreviewPanel.inset,
            height: PreviewPanel.maxCardHeight + 2 * PreviewPanel.inset)

        @Test(arguments: Sweep.allCases)
        func theEdgesOnlyMoveOutward(_ sweep: Sweep) throws {
            var frames: [(length: CGFloat, image: CGImage, near: Int, far: Int)] = []
            for index in 0...Self.steps {
                let grown = CGFloat(index) * Self.step
                let (width, height): (CGFloat, CGFloat) =
                    switch sweep {
                    case .widening: (96 + grown, Brand.Panel.pillHeight)
                    case .growingTaller: (200, Brand.Panel.pillHeight + grown)
                    }
                let image = try #require(Self.render(width: width, height: height))
                let edges = try #require(
                    Self.edges(in: image, across: sweep == .widening ? .horizontal : .vertical),
                    "frame \(index) drew no pill")
                frames.append(
                    (sweep == .widening ? width : height, image, edges.near, edges.far))
            }
            try Self.writeStrip(frames, sweep: sweep)

            let first = try #require(frames.first)
            let last = try #require(frames.last)
            try #require(
                last.far - last.near > first.far - first.near,
                "the pill drew no wider or taller: \(first.far - first.near) px to \(last.far - last.near) px"
            )
            var backwards: [String] = []
            for (before, after) in zip(frames, frames.dropFirst()) {
                let near = after.near > before.near
                let far =
                    switch sweep {
                    case .widening: after.far < before.far
                    case .growingTaller: after.far != first.far
                    }
                if near || far {
                    backwards.append(
                        "\(before.length) pt -> \(after.length) pt: near \(before.near) -> \(after.near), far \(before.far) -> \(after.far)"
                    )
                }
            }
            #expect(
                backwards.isEmpty,
                "\(backwards.count) of \(frames.count - 1) steps moved an edge inward or off its anchor, in backing pixels at \(Self.scale)x:\n\(backwards.prefix(12).joined(separator: "\n"))"
            )
        }

        private static func pill(width: CGFloat, height: CGFloat) -> some View {
            Color.clear
                .modifier(PanelLength(axis: .horizontal, length: width))
                .modifier(PanelLength(axis: .vertical, length: height))
                .background(
                    Color.black,
                    in: RoundedRectangle(cornerRadius: Brand.Panel.cornerRadius, style: .continuous)
                )
                .padding(PreviewPanel.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .environment(\.displayScale, CGFloat(scale))
        }

        private static func render(width: CGFloat, height: CGFloat) -> CGImage? {
            Offscreen.host(
                pill(width: width, height: height), size: .fixed(window), appearance: .light
            ) { host in
                let image = Offscreen.draw(host, scale: scale)
                return (image.representations.first as? NSBitmapImageRep)?.cgImage
            }
        }

        private static func edges(in image: CGImage, across axis: Axis) -> (near: Int, far: Int)? {
            let pixels = Sheet.Pixels(image)
            func dark(_ x: Int, _ y: Int) -> Bool { pixels.pixel(x, y).0 < 128 }
            let center = pixels.width / 2
            let column = (0..<pixels.height).filter { dark(center, $0) }
            guard let top = column.first, let bottom = column.last else { return nil }
            guard axis == .horizontal else { return (top, bottom) }
            let middle = (top + bottom) / 2
            let row = (0..<pixels.width).filter { dark($0, middle) }
            guard let left = row.first, let right = row.last else { return nil }
            return (left, right)
        }

        private static func writeStrip(
            _ frames: [(length: CGFloat, image: CGImage, near: Int, far: Int)], sweep: Sweep
        ) throws {
            guard let first = frames.first else { return }
            let half = 16
            let pixels = Sheet.Pixels(first.image)
            let center = pixels.width / 2
            let column = (0..<pixels.height).filter { pixels.pixel(center, $0).0 < 128 }
            let middle = ((column.first ?? 0) + (column.last ?? 0)) / 2
            let crop =
                switch sweep {
                case .widening:
                    CGRect(x: first.far - half, y: middle - half, width: 2 * half, height: 2 * half)
                case .growingTaller:
                    CGRect(x: center - half, y: first.far - half, width: 2 * half, height: 2 * half)
                }
            let shown = frames.prefix(22).compactMap { frame in
                frame.image.cropping(to: crop).map {
                    (label: String(format: "%.1f pt, far %d", frame.length, frame.far), image: $0)
                }
            }
            let name = "pill-edges-\(sweep.rawValue)"
            guard let sheet = Sheet.strip(title: name, frames: shown, scale: 6) else { return }
            try Offscreen.write(sheet, named: name)
            if let artifacts = ProcessInfo.processInfo.environment["SNAPSHOT_ARTIFACTS"] {
                try Sheet.write(
                    sheet, to: URL(filePath: artifacts).appending(path: "motion-strip/\(name).png"))
            }
        }
    }
}
