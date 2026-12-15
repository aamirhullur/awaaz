import SwiftUI

// ADR 0011 D373
struct SpeakerNameButton: View {
    let name: String
    var trailing = ""
    var isEveryoneElse = false
    let lines: Int
    let canRename: Bool
    @Binding var isRenaming: Bool
    var suggestion: SpeakerSuggestion?
    let rename: (String) -> Void

    var body: some View {
        Button {
            isRenaming = true
        } label: {
            Text(name + trailing)
                .contentTransition(.opacity)
        }
        .buttonStyle(SpeakerNameButtonStyle(name: name, isOpen: isRenaming))
        .disabled(!canRename)
        .help(canRename ? "Rename \(name)" : "You can rename speakers once the call stops")
        .popover(isPresented: $isRenaming, arrowEdge: .bottom) {
            SpeakerRenameView(
                name: name, lines: lines, isEveryoneElse: isEveryoneElse,
                suggestion: suggestion.map { suggestion in
                    SpeakerSuggestion(name: suggestion.name) {
                        isRenaming = false
                        suggestion.accept()
                    }
                }
            ) { newName in
                isRenaming = false
                rename(newName)
            } cancel: {
                isRenaming = false
            }
        }
        .accessibilityLabel(name)
        .accessibilityIdentifier("meetings.person")
    }
}

struct SpeakerNameButtonStyle: ButtonStyle {
    let name: String
    var isOpen = false

    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration, name: name, isOpen: isOpen)
    }

    private struct Styled: View {
        let configuration: Configuration
        let name: String
        let isOpen: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let wash = Brand.Meetings.nameWash
            let reach = Brand.Meetings.nameReach
            configuration.label
                .background(alignment: .leading) {
                    Text(name)
                        .hidden()
                        .lineLimit(1)
                        .background {
                            RoundedRectangle(
                                cornerRadius: Brand.Meetings.nameWashRadius, style: .continuous
                            )
                            .fill(fill)
                            .padding(.horizontal, -wash)
                        }
                }
                .padding(.vertical, reach)
                .contentShape(Rectangle())
                .padding(.vertical, -reach)
                .onHover { isHovered = $0 && isEnabled }
                .animation(Brand.Motion.fade, value: isHovered)
        }

        private var fill: Color {
            if isOpen || configuration.isPressed { return Brand.Color.picked }
            return isHovered ? Brand.Color.hover : .clear
        }
    }
}
