import SwiftUI

// ADR 0011 D373
struct MeetingPeopleLine: View {
    struct Item: Equatable {
        var before = ""
        let person: Int
        var after = ""
    }

    let people: [MeetingConversation.Person]
    var lines: [MeetingConversation.Voice: Int] = [:]
    let canRename: Bool
    let rename: (MeetingConversation.Voice, String) -> Void
    // ADR 0011 D402
    var suggestions: [UUID: SuggestedName] = [:]
    let accept: (UUID) -> Void
    // ADR 0011 D421
    var show: ((Int64) -> Void)?
    @State private var renaming: MeetingConversation.Voice?

    var body: some View {
        WrappingLine {
            ForEach(Self.items(of: people.map(\.name)), id: \.person) { item in
                HStack(spacing: 0) {
                    if !item.before.isEmpty {
                        Text(item.before)
                    }
                    let person = people[item.person]
                    let offered = SpeakerSuggestion(
                        for: person.voice, in: suggestions, canRename: canRename,
                        accept: accept, show: show)
                    SpeakerNameButton(
                        name: person.name, trailing: offered == nil ? item.after : "",
                        isEveryoneElse: person.voice == .them,
                        lines: lines[person.voice] ?? 0, canRename: canRename,
                        isRenaming: binding(for: person.voice), suggestion: offered
                    ) { name in
                        rename(person.voice, name)
                    }
                    .layoutPriority(1)
                    if let offered {
                        SpeakerSuggestionButton(
                            suggestion: offered, speaker: person.name, trailing: item.after)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("With \(people.map(\.name).formatted(.list(type: .and)))")
    }

    private func binding(for voice: MeetingConversation.Voice) -> Binding<Bool> {
        Binding {
            renaming == voice
        } set: { isOn in
            if isOn { renaming = voice } else if renaming == voice { renaming = nil }
        }
    }

    static func items(of names: [String]) -> [Item] {
        let mark = "\u{1}"
        let texts = ("With " + names.map { _ in mark }.formatted(.list(type: .and)))
            .components(separatedBy: mark)
        return names.indices.map {
            Item(before: $0 == 0 ? texts[0] : "", person: $0, after: texts[$0 + 1])
        }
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
