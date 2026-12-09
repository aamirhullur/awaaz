import SwiftUI

// ADR 0011 D373
struct SpeakerRenameView: View {
    let name: String
    let lines: Int
    var isEveryoneElse = false
    var suggestion: SpeakerSuggestion?
    let rename: (String) -> Void
    let cancel: () -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(
        name: String, lines: Int, isEveryoneElse: Bool = false,
        suggestion: SpeakerSuggestion? = nil,
        rename: @escaping (String) -> Void, cancel: @escaping () -> Void
    ) {
        self.name = name
        self.lines = lines
        self.isEveryoneElse = isEveryoneElse
        self.suggestion = suggestion
        self.rename = rename
        self.cancel = cancel
        _draft = State(initialValue: name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            // ADR 0011 D398
            if let suggestion {
                HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                    Text("Sounds like \(suggestion.name)")
                        .font(Brand.Font.historyMeta)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Use", action: suggestion.accept)
                        .buttonStyle(.awaaz)
                        .accessibilityLabel("Name it \(suggestion.name)")
                        .accessibilityIdentifier("meetings.rename.suggestion")
                }
            }
            TextField("Name", text: $draft)
                .awaazField(focused: focused)
                .focused($focused)
                .onSubmit(commit)
                .accessibilityLabel("Name")
                .accessibilityIdentifier("meetings.rename.field")
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                if isEveryoneElse {
                    Text("\(name) is everyone else on the call, not yet sorted by voice.")
                        .foregroundStyle(Brand.Color.textPrimary)
                }
                Text(
                    lines == 1
                        ? "Renames its one line." : "Renames all \(lines) lines of this voice.")
            }
            .font(Brand.Font.historyMeta)
            .foregroundStyle(Brand.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Brand.Spacing.sm) {
                Spacer(minLength: 0)
                Button("Cancel", action: cancel)
                    .buttonStyle(.awaaz)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("meetings.rename.cancel")
                Button("Rename", action: commit)
                    .buttonStyle(.awaazPrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canRename)
                    .accessibilityIdentifier("meetings.rename.save")
            }
        }
        .padding(Brand.Spacing.md)
        .frame(width: Brand.Meetings.renameWidth)
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meetings.rename")
    }

    private var trimmed: String {
        MeetingsModel.speakerName(draft)
    }

    private var canRename: Bool {
        !trimmed.isEmpty && trimmed != name
    }

    private func commit() {
        if trimmed == name {
            cancel()
        } else if canRename {
            rename(trimmed)
        }
    }
}
