import SwiftUI

// ADR 0011 D404
struct LineLanes: View {
    let line: LineModel
    let call: LineCall

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(named.enumerated()), id: \.element.id) { index, person in
                LineLaneName(call: call, person: person, line: line)
                    .modifier(LineLanePlace(lane: index))
            }
            if named.count < call.people.count {
                Text("\(call.people.count - named.count) others")
                    .font(Brand.Line.laneName)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .lineLimit(1)
                    .help(call.people.dropFirst(named.count).map(\.name).formatted())
                    .modifier(LineLanePlace(lane: named.count))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // ADR 0011 D404
    private var named: ArraySlice<MeetingConversation.Person> {
        Self.named(of: call.people)
    }

    // ADR 0011 D404
    static func named(
        of people: [MeetingConversation.Person]
    ) -> ArraySlice<MeetingConversation.Person> {
        people.count > Brand.Line.mostLanes
            ? people.prefix(Brand.Line.mostLanes - 1) : people[...]
    }
}

// ADR 0011 D404
private struct LineLanePlace: ViewModifier {
    let lane: Int

    func body(content: Content) -> some View {
        content
            .frame(
                width: Brand.Line.laneGutter - Brand.Spacing.md,
                height: Brand.Line.laneLabelHeight, alignment: .leading
            )
            .offset(
                x: Brand.Line.margin,
                y: LineGeometry.lane(lane) - Brand.Line.laneLabelHeight / 2)
    }
}

// ADR 0011 D404
private struct LineLaneName: View {
    let call: LineCall
    let person: MeetingConversation.Person
    let line: LineModel
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var isRenaming = false

    var body: some View {
        let model = appState.transcripts
        let isOpen = model.openID == call.id
        let suggestion =
            isOpen
            ? SpeakerSuggestion(
                for: person.voice, in: model.suggestions, canRename: model.canRenameOpen
            ) { speaker in
                withAnimation(Brand.Motion.fade) { model.accept(speaker, undo: undoManager) }
            } : nil
        Group {
            if let suggestion {
                Button("Is this \(suggestion.name)?", action: suggestion.accept)
                    .buttonStyle(LineChipStyle())
                    .help(
                        "This voice sounds like \(suggestion.name). Click to name every line of it."
                    )
                    .accessibilityIdentifier("line.isThis")
            } else {
                SpeakerNameButton(
                    name: person.name, isEveryoneElse: person.voice == .them, lines: lines,
                    canRename: isOpen && model.canRenameOpen, isRenaming: $isRenaming
                ) { name in
                    withAnimation(Brand.Motion.fade) {
                        model.rename(person.voice, to: name, undo: undoManager)
                    }
                }
                .foregroundStyle(
                    person.voice == .you ? Brand.Color.listening : Brand.Color.textSecondary)
            }
        }
        .font(Brand.Line.laneName)
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private var lines: Int {
        appState.transcripts.conversation?.lineCounts[person.voice] ?? 0
    }
}

struct LineChipStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Brand.Color.textPrimary)
            .padding(Brand.Line.chipPadding)
            .background(Brand.Color.control, in: Capsule(style: .circular))
            .overlay {
                Capsule(style: .circular).strokeBorder(
                    Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
            }
            .contentShape(Capsule(style: .circular))
            .scaleEffect(configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1)
            .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
    }
}
