import AppKit
import ApplicationServices

// ADR 0013 D115
nonisolated struct AXElement: @unchecked Sendable, CustomStringConvertible {
    let raw: AXUIElement

    // ADR 0013 D116
    static func application(_ pid: pid_t) -> AXElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 4)
        return AXElement(raw: element)
    }

    func attribute(_ name: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private func string(_ name: String) -> String? {
        Self.text(attribute(name))
    }

    private func bool(_ name: String) -> Bool? {
        (attribute(name) as? NSNumber)?.boolValue
    }

    var role: String? { string("AXRole") }
    var subrole: String? { string("AXSubrole") }
    var identifier: String? { string("AXIdentifier") }
    var title: String? { string("AXTitle") }
    // ADR 0013 D117
    var label: String? { string("AXDescription") }
    var value: String? { string("AXValue") }
    var help: String? { string("AXHelp") }
    var isSelected: Bool? { bool("AXSelected") }
    var isEnabled: Bool? { bool("AXEnabled") }

    // ADR 0013 D118
    var frame: CGRect? {
        Self.frame(position: attribute("AXPosition"), size: attribute("AXSize"))
    }

    var children: [AXElement] {
        (attribute("AXChildren") as? [AXUIElement] ?? []).map(AXElement.init)
    }

    var parent: AXElement? {
        guard let value = attribute("AXParent"), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return AXElement(raw: value as! AXUIElement)
    }

    var windows: [AXElement] {
        (attribute("AXWindows") as? [AXUIElement] ?? []).map(AXElement.init)
    }

    var focusedWindow: AXElement? {
        guard let value = attribute("AXFocusedWindow"), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return AXElement(raw: value as! AXUIElement)
    }

    // ADR 0013 D119
    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(raw, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    var customActions: [String] {
        actions.compactMap { action in
            let first = action.split(separator: "\n").first.map(String.init) ?? action
            return first.hasPrefix("Name:") ? String(first.dropFirst(5)) : nil
        }
    }

    // ADR 0013 D120
    var snapshot: AXSnapshot {
        let names = [
            "AXRole", "AXSubrole", "AXIdentifier", "AXTitle", "AXDescription", "AXValue",
            "AXPosition", "AXSize", "AXSelected", "AXEnabled",
        ]
        var values: CFArray?
        guard
            AXUIElementCopyMultipleAttributeValues(raw, names as CFArray, [], &values)
                == .success,
            let list = values as? [AnyObject], list.count == names.count
        else { return AXSnapshot() }
        let read = list.map(Self.present)
        return AXSnapshot(
            role: Self.text(read[0]), subrole: Self.text(read[1]), identifier: Self.text(read[2]),
            title: Self.text(read[3]), label: Self.text(read[4]), value: Self.text(read[5]),
            frame: Self.frame(position: read[6], size: read[7]),
            isSelected: (read[8] as? NSNumber)?.boolValue,
            isEnabled: (read[9] as? NSNumber)?.boolValue)
    }

    private static func present(_ value: AnyObject) -> AnyObject? {
        if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError {
            return nil
        }
        if value is NSNull { return nil }
        return value
    }

    private static func text(_ value: AnyObject?) -> String? {
        guard let value else { return nil }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        if let text = value as? NSAttributedString { return text.string }
        return nil
    }

    private static func frame(position: AnyObject?, size: AnyObject?) -> CGRect? {
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
            CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: point, size: extent)
    }

    func descendants(maxDepth: Int = 64) -> [AXElement] {
        var found: [AXElement] = []
        var level = [self]
        var depth = 0
        while !level.isEmpty, depth < maxDepth {
            let next = level.flatMap(\.children)
            found.append(contentsOf: next)
            level = next
            depth += 1
        }
        return found
    }

    func all(_ query: AXQuery) -> [AXElement] {
        descendants().filter { query.matches($0.snapshot) }
    }

    func first(_ query: AXQuery) -> AXElement? {
        var level = [self]
        var depth = 0
        while !level.isEmpty, depth < 64 {
            let next = level.flatMap(\.children)
            if let match = next.first(where: { query.matches($0.snapshot) }) { return match }
            level = next
            depth += 1
        }
        return nil
    }

    // ADR 0013 D121
    func perform(_ action: String) throws {
        let result = AXUIElementPerformAction(raw, action as CFString)
        guard result == .success else {
            throw E2EError("\(action) on \(self) failed with \(result.rawValue)")
        }
    }

    // ADR 0013 D122
    static let settledPressErrors: Set<AXError> = [
        .failure, .cannotComplete, .attributeUnsupported, .invalidUIElement,
    ]

    func press() throws {
        let result = AXUIElementPerformAction(raw, "AXPress" as CFString)
        guard result == .success || Self.settledPressErrors.contains(result) else {
            throw E2EError("AXPress on \(self) failed with \(result.rawValue)")
        }
    }

    func perform(named name: String) throws {
        guard
            let action = actions.first(where: {
                ($0.split(separator: "\n").first.map(String.init) ?? $0) == "Name:\(name)"
            })
        else { throw E2EError("\(self) has no action \(name), only \(actions)") }
        try perform(action)
    }

    func set(_ name: String, _ value: AnyObject) throws {
        let result = AXUIElementSetAttributeValue(raw, name as CFString, value)
        guard result == .success else {
            throw E2EError("setting \(name) on \(self) failed with \(result.rawValue)")
        }
    }

    func set(value: String) throws {
        try set("AXValue", value as NSString)
    }

    // ADR 0013 D123
    func setSelected(_ selected: Bool = true) throws {
        let result = AXUIElementSetAttributeValue(
            raw, "AXSelected" as CFString, selected ? kCFBooleanTrue : kCFBooleanFalse)
        guard result == .success || Self.settledPressErrors.contains(result) else {
            throw E2EError("selecting \(self) failed with \(result.rawValue)")
        }
    }

    func setFocused(_ focused: Bool = true) throws {
        try set("AXFocused", focused ? kCFBooleanTrue : kCFBooleanFalse)
    }

    func ancestor(role wanted: String) -> AXElement? {
        var current: AXElement? = self
        var steps = 0
        while let element = current, steps < 32 {
            if element.role == wanted { return element }
            current = element.parent
            steps += 1
        }
        return nil
    }

    var description: String {
        let snapshot = snapshot
        var parts = [snapshot.role ?? "?"]
        if let identifier = snapshot.identifier { parts.append("id=\(identifier)") }
        if let text = snapshot.text { parts.append("\"\(text.prefix(60))\"") }
        return parts.joined(separator: " ")
    }

    func dump(maxDepth: Int = 40) -> String {
        var lines: [String] = []
        func walk(_ element: AXElement, _ depth: Int) {
            let snapshot = element.snapshot
            var line = String(repeating: "  ", count: depth) + (snapshot.role ?? "?")
            if let subrole = snapshot.subrole { line += "/\(subrole)" }
            if let identifier = snapshot.identifier { line += " id=\(identifier)" }
            if let title = snapshot.title, !title.isEmpty { line += " title=\(title)" }
            if let label = snapshot.label, !label.isEmpty { line += " label=\(label)" }
            if let value = snapshot.value, !value.isEmpty { line += " value=\(value.prefix(80))" }
            if let frame = snapshot.frame { line += " \(frame)" }
            lines.append(line)
            guard depth < maxDepth else { return }
            for child in element.children { walk(child, depth + 1) }
        }
        walk(self, 0)
        return lines.joined(separator: "\n")
    }
}
