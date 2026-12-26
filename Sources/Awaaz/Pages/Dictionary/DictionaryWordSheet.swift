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

    private enum Field: Hashable {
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
            initialValue: draft
                ?? request.row.map { DictionaryDraft(kind: request.kind, editing: $0) }
                ?? DictionaryDraft(kind: request.kind))
    }

    var body: some View {
        let _ = BenchCount.hit("DictionaryWordSheet")
        AwaazSheet(
            title: title, message: Text(message), identifier: "\(prefix).sheet",
            action: .init(
                title: request.row == nil ? "Add" : "Save", isEnabled: canSave,
                identifier: "\(prefix).confirm", perform: confirm),
            cancel: { dismiss() }
        ) {
            VStack(alignment: .leading, spacing: Brand.Spacing.md) {
                AwaazLabeledField(label: heardTitle) {
                    TextField(heardTitle, text: $draft.heard, prompt: Text(heardPrompt))
                        .focused($focus, equals: .heard)
                        .awaazField(isInvalid: isTaken, focused: focus == .heard)
                        .accessibilityLabel(heardTitle)
                        .accessibilityIdentifier("\(prefix).heard")
                }
                AwaazLabeledField(label: writtenTitle) {
                    TextField(writtenTitle, text: $draft.written, prompt: Text(writtenPrompt))
                        .focused($focus, equals: .written)
                        .awaazField(focused: focus == .written)
                        .accessibilityLabel(writtenTitle)
                        .accessibilityIdentifier("\(prefix).written")
                }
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

    private var result: Result<[DictionaryRows.Edit], DictionaryDraft.Problem> {
        draft.edits(among: rows)
    }

    private var problem: DictionaryDraft.Problem? {
        if case .failure(let problem) = result { return problem }
        return nil
    }

    private var canSave: Bool {
        if case .success = result { return true }
        return false
    }

    private var isTaken: Bool {
        if case .taken? = problem { return true }
        return false
    }

    private func confirm() {
        guard case .success(let edits) = result else { return }
        dismiss()
        save(edits)
    }

    private var isSnippet: Bool { request.kind == .snippet }

    private var prefix: String {
        let noun = isSnippet ? "Snippet" : "Word"
        return "dictionary.\(request.row == nil ? "add" : "edit")\(noun)"
    }

    private var title: String {
        switch (request.row == nil, isSnippet) {
        case (true, false): "Add a word"
        case (true, true): "Add a snippet"
        case (false, false): "Edit word"
        case (false, true): "Edit snippet"
        }
    }

    private var message: String {
        isSnippet
            ? "Say the words and awaaz types the text in their place."
            : "Leave Heard empty for a word awaaz should simply know, like a name or a product."
    }

    private var heardTitle: String { isSnippet ? "Say" : "Heard" }
    private var writtenTitle: String { isSnippet ? "Expands to" : "Written as" }
    private var heardPrompt: String { isSnippet ? "my email" : "Any spelling" }
    private var writtenPrompt: String { isSnippet ? "name@example.com" : "Flickr" }

    private var previewHint: String {
        isSnippet ? "What you say and what lands will show here." : "The word will show here."
    }

    private var previewLabel: String {
        guard let pair = draft.preview else { return previewHint }
        return "\(pair.heard ?? "Any spelling"), written as \(pair.written)"
    }
}
