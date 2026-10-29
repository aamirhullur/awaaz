import SwiftUI

/// Add a word, Add a snippet and Edit, one sheet: Heard and Written as (Say and Expands to for
/// a snippet), a live preview of the pair as the Dictionary draws it, the amber heard side
/// struck through and the blue written side, and a line when the heard side is taken. Add stays
/// off until the draft can be saved; Return adds, Escape cancels.
struct DictionaryWordSheet: View {
    /// What the sheet was opened for.
    struct Request: Identifiable {
        let kind: DictionaryDraft.Kind
        /// The row to edit; nil to add one.
        let row: DictionaryRow?

        var id: String {
            "\(kind == .snippet ? "snippet" : "word").\(row?.id ?? "new")"
        }
    }

    let request: Request
    /// The table as stored, for the taken check.
    let rows: [DictionaryRow]
    let save: ([DictionaryRows.Edit]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DictionaryDraft
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case heard
        case written
    }

    /// A sheet for `request`; `draft`, for the offscreen UI tests, starts it with the fields
    /// already typed.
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

    /// The pair as it will read in the list, on a well; a hint until there is something to
    /// show.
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

    // MARK: Copy

    private var isSnippet: Bool { request.kind == .snippet }

    /// The identifier prefix, `dictionary.addWord`, `dictionary.addSnippet` or
    /// `dictionary.editWord`.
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
