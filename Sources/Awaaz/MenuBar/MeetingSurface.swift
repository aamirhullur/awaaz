import AppKit
import SwiftUI

// ADR 0011 D381
struct MeetingSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let dark = colorScheme == .dark
        let increased = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                Material(radius: radius)
                    .overlay { shape.fill(Brand.Color.background.opacity(Brand.Meeting.base)) }
            }
            .overlay {
                shape.inset(by: Brand.Panel.edgeWidth)
                    .strokeBorder(
                        Brand.Panel.innerEdge(dark: dark, increasedContrast: increased),
                        lineWidth: Brand.Panel.edgeWidth)
            }
            .overlay {
                shape.strokeBorder(
                    Brand.Panel.outerEdge(dark: dark, increasedContrast: increased),
                    lineWidth: Brand.Panel.edgeWidth)
            }
    }

    private struct Material: NSViewRepresentable {
        let radius: CGFloat

        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .popover
            view.blendingMode = .behindWindow
            view.state = .active
            view.maskImage = Self.mask(radius: radius)
            return view
        }

        func updateNSView(_ view: NSVisualEffectView, context: Context) {}

        private static func mask(radius: CGFloat) -> NSImage {
            let cap = (radius * Brand.Meeting.continuousReach).rounded(.up)
            let side = cap * 2 + 1
            let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.addPath(
                    RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
                        .cgPath)
                context.setFillColor(NSColor.black.cgColor)
                context.fillPath()
                return true
            }
            image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
            image.resizingMode = .stretch
            return image
        }
    }
}

extension View {
    func meetingSurface(radius: CGFloat) -> some View {
        modifier(MeetingSurface(radius: radius))
    }
}
