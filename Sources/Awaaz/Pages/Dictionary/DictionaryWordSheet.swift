import SwiftUI

struct DictionaryWordSheet: View {
    struct Request: Identifiable {
        let kind: DictionaryDraft.Kind
        let row: DictionaryRow?

        var id: String {
            "\(kind == .snippet ? "snippet" : "word").\(row?.id ?? "new")"
        }
    }

    let request: Request
    let rows: [DictionaryRow]
    let save: ([DictionaryRows.Edit]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DictionaryDraft
    @FocusState private var focus: Field?

    private enum Field: String {
        case heard
        case written
    }

    // ADR 0013 D70
    init(
        request: Request, rows: [DictionaryRow], draft: DictionaryDraft? = nil,
        save: @escaping ([DictionaryRows.Edit]) -> Void
    ) {
        self.request = request
        self.rows = rows
        self.save = save
        _draft = State(
            initialValue: draft ?? DictionaryDraft(kind: request.kind, editing: request.row))
    }

    var body: some View {
        let problem = problem
        AwaazSheet(
            title: title, message: Text(message), identifier: "\(prefix).sheet",
            action: .init(
                title: request.row == nil ? "Add" : "Save", isEnabled: problem == nil,
                identifier: "\(prefix).confirm", perform: confirm),
            cancel: { dismiss() }
        ) {
            VStack(alignment: .leading, spacing: Brand.Spacing.md) {
                field(
                    .heard, isSnippet ? "Say" : "Heard", text: $draft.heard,
                    prompt: isSnippet ? "my email" : "Any spelling",
                    isInvalid: problem?.message != nil)
                field(
                    .written, isSnippet ? "Expands to" : "Written as", text: $draft.written,
                    prompt: isSnippet ? "name@example.com" : "Flickr", isInvalid: false)
                preview
                if let message = problem?.message {
                    Text(message)
                        .font(Brand.Card.rowDetail)
                        .foregroundStyle(Brand.Color.danger)
                        .accessibilityIdentifier("\(prefix).problem")
                }
            }
        }
        .onAppear { focus = .heard }
    }

    private func field(
        _ field: Field, _ title: String, text: Binding<String>, prompt: String, isInvalid: Bool
    ) -> some View {
        AwaazLabeledField(label: title) {
            TextField(title, text: text, prompt: Text(prompt))
                .focused($focus, equals: field)
                .awaazField(isInvalid: isInvalid, focused: focus == field)
                .accessibilityLabel(title)
                .accessibilityIdentifier("\(prefix).\(field.rawValue)")
        }
    }

    private var preview: some View {
        HStack(spacing: Brand.Spacing.sm) {
            if let pair = draft.preview {
                Group {
                    if let heard = pair.heard {
                        DictionaryMark(text: heard, side: .heard)
                    } else {
                        Text("Any spelling")
                            .foregroundStyle(Brand.Color.textTertiary)
                    }
                    DictionaryArrow()
                    DictionaryMark(text: pair.written, side: .written)
                }
                .font(Brand.Sheet.preview)
            } else {
                Text(previewHint)
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .frame(maxWidth: .infinity, minHeight: Brand.Sheet.previewHeight, alignment: .leading)
        .background(
            Brand.Color.well,
            in: RoundedRectangle(cornerRadius: Brand.Card.radius, style: .continuous)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(previewLabel)
        .accessibilityIdentifier("\(prefix).preview")
    }

    private var problem: DictionaryDraft.Problem? {
        if case .failure(let problem) = draft.edits(among: rows) { problem } else { nil }
    }

    private func confirm() {
        guard case .success(let edits) = draft.edits(among: rows) else { return }
        dismiss()
        save(edits)
    }

    private var isSnippet: Bool { request.kind == .snippet }

    private var prefix: String {
        "dictionary.\(request.row == nil ? "add" : "edit")\(isSnippet ? "Snippet" : "Word")"
    }

    private var title: String {
        "\(request.row == nil ? "Add a" : "Edit") \(isSnippet ? "snippet" : "word")"
    }

    private var message: String {
        isSnippet
            ? "Say the words and awaaz types the text in their place."
            : "Leave Heard empty for a word awaaz should simply know, like a name or a product."
    }

    private var previewHint: String {
        isSnippet ? "What you say and what lands will show here." : "The word will show here."
    }

    private var previewLabel: String {
        guard let pair = draft.preview else { return previewHint }
        return "\(pair.heard ?? "Any spelling"), written as \(pair.written)"
    }
}
