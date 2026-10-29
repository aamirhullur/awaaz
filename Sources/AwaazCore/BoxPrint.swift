import Foundation

/// What a text box is remembered by, as Accessibility describes it: never its text. A box in a
/// web view usually has a DOM id or classes; a native one a placeholder or description.
public struct BoxPrint: Sendable, Equatable, Hashable, Codable {
    /// The element's role, such as AXTextArea.
    public var role: String
    /// The element's subrole, when it has one.
    public var subrole: String?
    /// The grey text shown while the box is empty.
    public var placeholder: String?
    /// The element's description, its accessible name.
    public var label: String?
    /// The DOM id, in a web view.
    public var domID: String?
    /// The DOM classes, in a web view, sorted.
    public var domClasses: [String]

    /// Creates a print; empty strings count as missing and classes are sorted.
    public init(
        role: String, subrole: String? = nil, placeholder: String? = nil, label: String? = nil,
        domID: String? = nil, domClasses: [String] = []
    ) {
        self.role = role
        self.subrole = subrole.nonEmpty
        self.placeholder = placeholder.nonEmpty
        self.label = label.nonEmpty
        self.domID = domID.nonEmpty
        self.domClasses = Array(Set(domClasses.filter { !$0.isEmpty })).sorted()
    }

    /// Whether `other` is the same box: the same role, then the same DOM id, or names alike
    /// enough, or, for boxes with no name, mostly the same DOM classes. A name that changes
    /// with the page, such as Slack's "Message #accounts" and "Message #general", still
    /// matches on the part that stays; classes an editor adds while it has focus (Tiptap's
    /// ProseMirror-focused) do not stop a match.
    public func matches(_ other: BoxPrint) -> Bool {
        guard role == other.role, subrole == other.subrole else { return false }
        if let domID, domID == other.domID { return true }
        if let placeholder, let theirs = other.placeholder {
            return Self.alike(placeholder, theirs)
        }
        if let label, let theirs = other.label {
            return Self.alike(label, theirs)
        }
        return Self.overlap(domClasses, other.domClasses) >= Self.classOverlap
    }

    /// How much of two class lists must be shared, of all the classes in either.
    static let classOverlap = 0.8

    /// The share of classes in both lists, of the classes in either; 0 when both are empty.
    static func overlap(_ one: [String], _ other: [String]) -> Double {
        let a = Set(one)
        let b = Set(other)
        let union = a.union(b)
        return union.isEmpty ? 0 : Double(a.intersection(b).count) / Double(union.count)
    }

    /// Whether the print says enough to find the box again: a DOM id, classes or a name.
    public var isDistinctive: Bool {
        domID != nil || !domClasses.isEmpty || placeholder != nil || label != nil
    }

    /// Two names are alike when they share their first word and the words they share from the
    /// start are at least half of the longer one.
    static func alike(_ one: String, _ other: String) -> Bool {
        let a = words(one)
        let b = words(other)
        guard let first = a.first, first == b.first else { return false }
        let shared = zip(a, b).prefix { $0 == $1 }.count
        return Double(shared) >= Double(max(a.count, b.count)) / 2
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

extension Optional where Wrapped == String {
    fileprivate var nonEmpty: String? {
        guard let self else { return nil }
        let trimmed = self.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
