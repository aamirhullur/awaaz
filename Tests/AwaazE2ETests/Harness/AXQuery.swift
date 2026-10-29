import CoreGraphics
import Foundation

/// What one Accessibility element reports, read once, so queries and layout checks are pure.
nonisolated struct AXSnapshot: Equatable, Sendable {
    var role: String?
    var subrole: String?
    var identifier: String?
    var title: String?
    /// AXDescription, the label SwiftUI's accessibilityLabel sets.
    var label: String?
    var value: String?
    var frame: CGRect?
    var isSelected: Bool?
    var isEnabled: Bool?

    init(
        role: String? = nil, subrole: String? = nil, identifier: String? = nil,
        title: String? = nil, label: String? = nil, value: String? = nil, frame: CGRect? = nil,
        isSelected: Bool? = nil, isEnabled: Bool? = nil
    ) {
        self.role = role
        self.subrole = subrole
        self.identifier = identifier
        self.title = title
        self.label = label
        self.value = value
        self.frame = frame
        self.isSelected = isSelected
        self.isEnabled = isEnabled
    }

    /// The text a person would read: the title, else the label, else the value.
    var text: String? {
        [title, label, value].compactMap { $0 }.first { !$0.isEmpty }
    }

    /// Every text the element carries, for a match on any of them.
    var texts: [String] {
        [title, label, value].compactMap { $0 }.filter { !$0.isEmpty }
    }
}

/// Finds elements by identifier, role and text, as the tests name them.
nonisolated struct AXQuery: Sendable, Equatable, CustomStringConvertible {
    /// How a text is matched.
    enum Match: Sendable, Equatable {
        case exact(String)
        case contains(String)
        case prefix(String)

        func matches(_ text: String) -> Bool {
            switch self {
            case .exact(let wanted): text == wanted
            case .contains(let wanted): text.localizedCaseInsensitiveContains(wanted)
            case .prefix(let wanted): text.hasPrefix(wanted)
            }
        }
    }

    var identifier: String?
    var identifierPrefix: String?
    var role: String?
    var subrole: String?
    var text: Match?

    /// The element with this accessibility identifier.
    static func id(_ identifier: String) -> AXQuery {
        AXQuery(identifier: identifier)
    }

    /// Elements whose identifier starts with `prefix`.
    static func idPrefix(_ prefix: String) -> AXQuery {
        AXQuery(identifierPrefix: prefix)
    }

    /// An element of `role` whose title, label or value is exactly `text`, or any of the role.
    static func role(_ role: String, _ text: String? = nil) -> AXQuery {
        AXQuery(role: role, text: text.map(Match.exact))
    }

    /// A button titled or labelled `title`.
    static func button(_ title: String) -> AXQuery {
        role("AXButton", title)
    }

    /// Any element whose title, label or value contains `text`.
    static func containing(_ text: String) -> AXQuery {
        AXQuery(text: .contains(text))
    }

    /// The same query, limited to `role`.
    func with(role: String) -> AXQuery {
        var query = self
        query.role = role
        return query
    }

    /// The same query, limited to a text match.
    func with(text: Match) -> AXQuery {
        var query = self
        query.text = text
        return query
    }

    func matches(_ element: AXSnapshot) -> Bool {
        if let identifier, element.identifier != identifier { return false }
        if let identifierPrefix, element.identifier?.hasPrefix(identifierPrefix) != true {
            return false
        }
        if let role, element.role != role { return false }
        if let subrole, element.subrole != subrole { return false }
        if let text, !element.texts.contains(where: text.matches) { return false }
        return true
    }

    var description: String {
        var parts: [String] = []
        if let identifier { parts.append("id \(identifier)") }
        if let identifierPrefix { parts.append("id prefix \(identifierPrefix)") }
        if let role { parts.append("role \(role)") }
        if let subrole { parts.append("subrole \(subrole)") }
        if let text { parts.append("text \(text)") }
        return parts.isEmpty ? "any element" : parts.joined(separator: ", ")
    }
}

/// The layout rules the screenshots are checked by, on frames in screen points with the origin
/// at the top left, as Accessibility reports them.
nonisolated enum Layout {
    /// Whether `inner` lies within `outer`, allowing `slack` points for hairlines and shadows.
    static func contains(_ outer: CGRect, _ inner: CGRect, slack: CGFloat = 1) -> Bool {
        outer.insetBy(dx: -slack, dy: -slack).contains(inner)
    }

    /// The part of a window below its title bar, where content must sit: the window's frame
    /// less `titlebarHeight` at the top.
    static func contentRect(window: CGRect, titlebarHeight: CGFloat) -> CGRect {
        CGRect(
            x: window.minX, y: window.minY + titlebarHeight, width: window.width,
            height: max(0, window.height - titlebarHeight))
    }

    /// Whether two frames overlap by more than `slack` points in both directions.
    static func overlaps(_ a: CGRect, _ b: CGRect, slack: CGFloat = 1) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > slack && shared.height > slack
    }

    /// The texts among `texts` broken a few letters to a line: a sliver narrower than
    /// `narrowest` points and taller than `lines` lines, inside `content` (text scrolled out of
    /// sight has no frame worth judging).
    static func squeezed(
        _ texts: [(text: String, frame: CGRect)], within content: CGRect,
        narrowest: CGFloat = 48, lines: Int = 3, lineHeight: CGFloat = 20
    ) -> [String] {
        texts.compactMap { item in
            guard content.intersects(item.frame), item.text.count > 3,
                item.frame.width > 0, item.frame.width < narrowest,
                item.frame.height > CGFloat(lines) * lineHeight
            else { return nil }
            return "\"\(item.text.prefix(30))\" in \(Int(item.frame.width)) pt"
        }
    }

    /// The frames among `frames` that break the rules: outside `content`, or over any of
    /// `chrome` (the traffic lights).
    static func misplaced(
        _ frames: [(name: String, frame: CGRect)], content: CGRect, chrome: [CGRect]
    ) -> [String] {
        frames.compactMap { item in
            if item.frame.isEmpty { return "\(item.name) has no size" }
            if !contains(content, item.frame) {
                return "\(item.name) at \(item.frame) is outside the content \(content)"
            }
            if chrome.contains(where: { overlaps($0, item.frame) }) {
                return "\(item.name) at \(item.frame) overlaps the window controls"
            }
            return nil
        }
    }
}
