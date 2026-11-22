import CoreGraphics
import Foundation

// ADR 0013 D124
nonisolated struct AXSnapshot: Equatable, Sendable {
    var role: String?
    var subrole: String?
    var identifier: String?
    var title: String?
    // ADR 0013 D125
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

    var text: String? {
        [title, label, value].compactMap { $0 }.first { !$0.isEmpty }
    }

    var texts: [String] {
        [title, label, value].compactMap { $0 }.filter { !$0.isEmpty }
    }
}

nonisolated struct AXQuery: Sendable, Equatable, CustomStringConvertible {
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

    static func id(_ identifier: String) -> AXQuery {
        AXQuery(identifier: identifier)
    }

    static func idPrefix(_ prefix: String) -> AXQuery {
        AXQuery(identifierPrefix: prefix)
    }

    static func role(_ role: String, _ text: String? = nil) -> AXQuery {
        AXQuery(role: role, text: text.map(Match.exact))
    }

    static func button(_ title: String) -> AXQuery {
        role("AXButton", title)
    }

    static func containing(_ text: String) -> AXQuery {
        AXQuery(text: .contains(text))
    }

    func with(role: String) -> AXQuery {
        var query = self
        query.role = role
        return query
    }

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

// ADR 0013 D126
nonisolated enum Layout {
    // ADR 0013 D127
    static func contains(_ outer: CGRect, _ inner: CGRect, slack: CGFloat = 1) -> Bool {
        outer.insetBy(dx: -slack, dy: -slack).contains(inner)
    }

    static func contentRect(window: CGRect, titlebarHeight: CGFloat) -> CGRect {
        CGRect(
            x: window.minX, y: window.minY + titlebarHeight, width: window.width,
            height: max(0, window.height - titlebarHeight))
    }

    static func overlaps(_ a: CGRect, _ b: CGRect, slack: CGFloat = 1) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > slack && shared.height > slack
    }

    // ADR 0013 D128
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
