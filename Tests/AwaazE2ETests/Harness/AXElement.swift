import AppKit
import ApplicationServices

/// One element of another app's Accessibility tree. Every read goes to the app, so a value read
/// twice can differ; `snapshot` reads the attributes the queries use at once.
nonisolated struct AXElement: @unchecked Sendable, CustomStringConvertible {
    let raw: AXUIElement

    /// The application element of `pid`, with a short messaging timeout so a busy app fails a
    /// read instead of hanging the test.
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
    /// AXDescription, which SwiftUI's accessibilityLabel sets.
    var label: String? { string("AXDescription") }
    var value: String? { string("AXValue") }
    var isSelected: Bool? { bool("AXSelected") }
    var isEnabled: Bool? { bool("AXEnabled") }

    /// The frame in screen points, origin at the top left of the main screen.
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

    /// The windows of an application element.
    var windows: [AXElement] {
        (attribute("AXWindows") as? [AXUIElement] ?? []).map(AXElement.init)
    }

    /// The action names, the custom ones as SwiftUI reports them (`Name:Copy` and more lines).
    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(raw, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    /// The custom action names, `Copy` for `Name:Copy`.
    var customActions: [String] {
        actions.compactMap { action in
            let first = action.split(separator: "\n").first.map(String.init) ?? action
            return first.hasPrefix("Name:") ? String(first.dropFirst(5)) : nil
        }
    }

    /// The attributes a query reads, in one round trip to the app.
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

    /// A value from a multiple read, nil where the app answered with an error.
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

    /// Every element under this one, breadth first.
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

    /// Runs an action: AXPress, AXConfirm, AXCancel, AXIncrement and the rest. The harness never
    /// runs AXRaise, which would order a window in front of the person's.
    func perform(_ action: String) throws {
        let result = AXUIElementPerformAction(raw, action as CFString)
        guard result == .success else {
            throw E2EError("\(action) on \(self) failed with \(result.rawValue)")
        }
    }

    /// The errors a press that worked can still return: the action closed or replaced the
    /// element (a confirmation's button, a link to another page), or the reply waited past the
    /// timeout. The caller waits for the press's effect instead.
    static let settledPressErrors: Set<AXError> = [
        .failure, .cannotComplete, .attributeUnsupported, .invalidUIElement,
    ]

    /// Presses the element, as a click would; see `settledPressErrors`.
    func press() throws {
        let result = AXUIElementPerformAction(raw, "AXPress" as CFString)
        guard result == .success || Self.settledPressErrors.contains(result) else {
            throw E2EError("AXPress on \(self) failed with \(result.rawValue)")
        }
    }

    /// Runs a custom action by its name, `Paste again` for SwiftUI's `Name:Paste again`.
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

    /// Selects a row, as a click would. A selection that swaps the page in front can answer
    /// with an error though it worked, so the caller waits for its effect.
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

    /// The closest ancestor with `role`, this element included.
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

    /// A readable dump of the tree under this element, for a failure's attachment.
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
