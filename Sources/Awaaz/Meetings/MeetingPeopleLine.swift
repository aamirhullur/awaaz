import SwiftUI

// ADR 0011 D373
struct MeetingPeopleLine: View {
    enum Piece: Equatable {
        case text(String)
        case person(Int)
    }

    let people: [MeetingConversation.Person]
    var lines: [MeetingConversation.Voice: Int] = [:]
    let canRename: Bool
    let rename: (MeetingConversation.Voice, String) -> Void
    // ADR 0011 D398
    var suggestions: [UUID: String] = [:]
    var accept: (UUID) -> Void = { _ in }
    @State private var renaming: MeetingConversation.Voice?

    var body: some View {
        let pieces = Self.pieces(of: people.map(\.name))
        WrappingLine {
            ForEach(Array(Self.items(of: pieces).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 0) {
                    if !item.before.isEmpty {
                        Text(item.before)
                    }
                    if let index = item.person, people.indices.contains(index) {
                        let person = people[index]
                        let offered = suggestion(for: person.voice)
                        SpeakerNameButton(
                            name: person.name, trailing: offered == nil ? item.after : "",
                            isEveryoneElse: person.voice == .them,
                            lines: lines[person.voice] ?? 0, canRename: canRename,
                            isRenaming: binding(for: person.voice), suggestion: offered
                        ) { name in
                            rename(person.voice, name)
                        }
                        if let offered {
                            SpeakerSuggestionButton(suggestion: offered, speaker: person.name)
                            if !item.after.isEmpty {
                                Text(item.after)
                            }
                        }
                    } else if !item.after.isEmpty {
                        Text(item.after)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("With \(people.map(\.name).formatted(.list(type: .and)))")
    }

    // ADR 0011 D398
    private func suggestion(for voice: MeetingConversation.Voice) -> SpeakerSuggestion? {
        guard canRename, case .speaker(let id) = voice, let name = suggestions[id] else {
            return nil
        }
        return SpeakerSuggestion(name: name) { accept(id) }
    }

    private func binding(for voice: MeetingConversation.Voice) -> Binding<Bool> {
        Binding {
            renaming == voice
        } set: { isOn in
            if isOn {
                renaming = voice
            } else if renaming == voice {
                renaming = nil
            }
        }
    }

    static func pieces(of names: [String]) -> [Piece] {
        let mark = "\u{1}"
        let formatted = names.indices.map { "\(mark)\($0)\(mark)" }.formatted(.list(type: .and))
        let parts = ("With " + formatted).components(separatedBy: mark)
        return parts.enumerated().compactMap { offset, part in
            if offset.isMultiple(of: 2) {
                return part.isEmpty ? nil : .text(part)
            }
            return Int(part).map(Piece.person)
        }
    }

    struct Item: Equatable {
        var before = ""
        var person: Int?
        var after = ""
    }

    static func items(of pieces: [Piece]) -> [Item] {
        var items: [Item] = []
        var leading = ""
        for piece in pieces {
            switch piece {
            case .text(let words) where items.isEmpty:
                leading += words
            case .text(let words):
                items[items.count - 1].after += words
            case .person(let index):
                items.append(Item(before: items.isEmpty ? leading : "", person: index))
            }
        }
        return items.isEmpty && !leading.isEmpty ? [Item(before: leading)] : items
    }
}

struct WrappingLine: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(of: subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.minY
        for row in rows(of: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = size(of: subviews[index], within: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width
            }
            y += row.height
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(of subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = size(of: subviews[index], within: width)
            if !row.indices.isEmpty, row.width + size.width > width {
                rows.append(row)
                row = Row()
            }
            row.indices.append(index)
            row.width += size.width
            row.height = max(row.height, size.height)
        }
        if !row.indices.isEmpty {
            rows.append(row)
        }
        return rows
    }

    private func size(of subview: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
}
