import AppKit

struct PreviewPlacement {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func origin(for size: CGSize, on screen: NSScreen) -> CGPoint {
        let base = defaultOrigin(for: size, on: screen)
        let offset = offset(on: screen)
        let bounds = screen.visibleFrame.insetBy(
            dx: Brand.Panel.edgeMargin, dy: Brand.Panel.edgeMargin)
        return CGPoint(
            x: min(
                max(base.x + offset.width, bounds.minX), max(bounds.minX, bounds.maxX - size.width)),
            y: min(
                max(base.y + offset.height, bounds.minY),
                max(bounds.minY, bounds.maxY - size.height)))
    }

    func remember(cardFrame frame: CGRect, on screen: NSScreen) {
        let base = defaultOrigin(for: frame.size, on: screen)
        let offset = CGSize(width: frame.origin.x - base.x, height: frame.origin.y - base.y)
        var offsets = stored()
        let key = Self.identifier(for: screen)
        if abs(offset.width) < 1, abs(offset.height) < 1 {
            offsets[key] = nil
        } else {
            offsets[key] = [offset.width, offset.height]
        }
        defaults.set(offsets, forKey: SettingsKey.previewOffsets)
    }

    func reset() {
        defaults.removeObject(forKey: SettingsKey.previewOffsets)
    }

    private func offset(on screen: NSScreen) -> CGSize {
        guard let pair = stored()[Self.identifier(for: screen)], pair.count == 2 else {
            return .zero
        }
        return CGSize(width: pair[0], height: pair[1])
    }

    private func defaultOrigin(for size: CGSize, on screen: NSScreen) -> CGPoint {
        let visible = screen.visibleFrame
        return CGPoint(
            x: visible.midX - size.width / 2, y: visible.minY + Brand.Panel.bottomInset)
    }

    private func stored() -> [String: [Double]] {
        defaults.dictionary(forKey: SettingsKey.previewOffsets) as? [String: [Double]] ?? [:]
    }

    // ADR 0011 D274
    private static func identifier(for screen: NSScreen) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber {
            return "display-\(number.intValue)"
        }
        return screen.localizedName
    }
}
