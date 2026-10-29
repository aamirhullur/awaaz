import AwaazCore
import AwaazStore
import SwiftUI

/// The Dictionary page of the window: at the top, where this build learns from fixes, the strip
/// saying what learning has learned with an Undo for the newest word, or how a word is learned
/// before then; under it the tabs, each a list in a card. `DictionaryHeader` counts the words
/// and carries the filter, the sort, the search and Add a word, which opens
/// `DictionaryWordSheet`, as editing a row does. All and Learned show Replacements, with the
/// words that only need to be known and the rules learned from fixes; Snippets and Never learn
/// their own. The health line under Replacements counts what else learning has done, beside the
/// clean slate. What the page lists is worked out and kept by `VocabularyModel`, which holds
/// the tab, the search, the filter and the sort.
struct DictionaryPage: View {
    @Environment(AppState.self) private var appState
    /// The Add or Edit sheet in front, if any.
    @State private var wordSheet: DictionaryWordSheet.Request?
    /// Why the last edit was refused, until the next one saves.
    @State private var refusal: String?
    @State private var confirmingRemoveAllLearned = false
    /// Whether the tabs leave Remove All Learned Words... less than its full width.
    @State private var removeAllIsShort = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DictionaryHeader(model: model, defaults: appState.defaults, add: add)
                sections
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            .padding(.top, Brand.PageHeader.top)
            .padding(.bottom, Brand.Window.pageMargin)
        }
        .disabled(model.store == nil)
        .flavorTitle(Page.dictionary.title)
        .sheet(item: $wordSheet) { request in
            DictionaryWordSheet(
                request: request,
                rows: request.kind == .snippet ? model.snippetRows : model.replacementRows,
                save: apply)
        }
        // Learning saves rules while the page is closed; their counts are read again on the way
        // in, with the sort picked last.
        .onAppear {
            model.sort = .load(from: appState.defaults)
            model.reload()
        }
    }

    /// The learning strip, the tabs and the table in front.
    private var sections: some View {
        VStack(alignment: .leading, spacing: Brand.Window.cardGap) {
            DictionaryLearnStrip(summary: model.learnSummary) { latest in
                refusal = nil
                appState.coordinator.learning.undoLearned(spoken: latest.heard)
            }
            DictionaryTabBar(
                selection: Binding(get: { model.tab }, set: { model.tab = $0 }),
                count: { model.tabCounts[$0] ?? 0 }
            ) {
                if model.tab.showsReplacements {
                    removeAllLearnedButton
                }
            }
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.size.width < Brand.Window.dictionaryRemoveAllFullMinWidth
            } action: { short in
                removeAllIsShort = short
            }
            tabContent
            if let error = refusal ?? model.error {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .padding(.leading, Brand.Spacing.xxs)
            }
        }
    }

    /// The table in front: Replacements on All and Learned, with the health line and how rows
    /// get there under it, or Snippets, or Never learn.
    @ViewBuilder private var tabContent: some View {
        switch model.tab {
        case .all, .learned:
            DictionaryTable(
                title: "Replacements", heardTitle: "Heard", writtenTitle: "Written as",
                rows: model.shownReplacements, footnote: replacementsFootnote,
                showsHistory: true, identifier: "dictionary.replacements",
                emptyTitle: emptyTitle, emptyMessage: emptyMessage,
                edit: { row in wordSheet = .init(kind: .replacement, row: row) },
                remove: { row in
                    apply(
                        (try? DictionaryRows.replacementEdits(from: row, to: nil, among: [])) ?? [])
                })
            if let lead = DictionaryRows.healthLead(model.health) {
                LearnHealthLine(
                    lead: lead, counts: DictionaryLearnSummary.otherCounts(model.health)
                )
                .padding(.leading, Brand.Spacing.xxs)
            }
            Text(
                "A word the recogniser should simply know, like a product name, is a replacement whose two sides match. Learned words come from your fixes: one to three words swapped, in text awaaz just pasted, for words that sound alike. An unusual word is added after one fix, anything else after the same fix in two takes. An everyday heard word is never swapped; the word you typed is added as a word instead. A learned word also catches other spellings that sound like it, until you change it back. Terminals, code editors and password fields are skipped."
            )
            .font(Brand.Font.historyMeta)
            .foregroundStyle(Brand.Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, Brand.Spacing.xxs)
        case .snippets:
            DictionaryTable(
                title: "Snippets", heardTitle: "Say", writtenTitle: "Expands to",
                rows: model.shownSnippets, footnote: nil, readsWords: false,
                identifier: "dictionary.snippets",
                emptyTitle: model.isSearching ? "No matches" : "No snippets yet",
                emptyMessage: !model.isSearching
                    ? "Say a few words and awaaz types a longer text in their place."
                    : "Nothing said or expanded matches.",
                edit: { row in wordSheet = .init(kind: .snippet, row: row) },
                remove: { row in
                    apply((try? DictionaryRows.snippetEdits(from: row, to: nil, among: [])) ?? [])
                })
        case .neverLearn:
            NeverLearnTable(pairs: model.shownNeverLearn) { pair in
                refusal = nil
                model.removeNeverLearn(pair)
            }
        }
    }

    /// Opens Add a word, or Add a snippet on Snippets; on Learned it turns to All first, and
    /// the filter to All kinds, so the new row stays in view once saved.
    private func add() {
        if model.tab == .learned {
            model.tab = .all
        }
        model.filter = .all
        wordSheet = .init(kind: model.tab == .snippets ? .snippet : .replacement, row: nil)
    }

    /// Removes every learned rule after a confirmation: a clean slate, so none goes on Never
    /// learn and the same fixes can teach them again; rules typed by hand stay.
    private var removeAllLearnedButton: some View {
        // The short title where the full one does not fit beside the tabs, as in a narrow
        // window; VoiceOver and the help read the full one either way. Chosen by the tabs'
        // width rather than a `ViewThatFits`, since the list scrolls past it.
        Button(removeAllIsShort ? "Remove All..." : "Remove All Learned Words...") {
            confirmingRemoveAllLearned = true
        }
        .accessibilityLabel("Remove All Learned Words...")
        .buttonStyle(.awaazSmallDestructive)
        .help("Remove every word learned from your fixes")
        .disabled(model.learnedCount == 0)
        .accessibilityIdentifier("dictionary.removeAllLearned")
        .awaazConfirmation(
            Self.removeAllLearnedConfirmation(learnedCount: model.learnedCount),
            isPresented: $confirmingRemoveAllLearned
        ) {
            refusal = nil
            model.tab = .all
            model.removeAllLearned()
        }
    }

    /// The Replacements list while it has no rows: what found none, the search or the filter,
    /// and before either, on Learned, how a word is learned.
    private var emptyTitle: String {
        if model.isSearching || model.filter != .all { return "No matches" }
        return model.tab == .learned ? "Nothing learned yet" : "No words yet"
    }

    private var emptyMessage: String {
        if model.isSearching { return "Nothing heard or written matches." }
        if model.filter != .all { return "No row fits the filter." }
        return model.tab == .learned
            ? "Fix a misheard word where awaaz pasted it, and it is learned here."
            : "Add a name or a product awaaz should spell your way."
    }

    /// What Remove All Learned Words... asks first, with `learnedCount` learned rules.
    static func removeAllLearnedConfirmation(learnedCount: Int) -> AwaazConfirmation {
        let rules =
            learnedCount == 1
            ? "The 1 rule learned from your fixes goes"
            : "The \(learnedCount) rules learned from your fixes go"
        return AwaazConfirmation(
            title: "Remove every learned word?",
            message:
                "\(rules), and rules you typed stay. Nothing is put on Never learn, so the same fixes can teach them again.",
            confirmTitle: "Remove All", identifier: "dictionary.removeAllLearned.sheet")
    }

    /// Under Replacements: what Remove does to a learned row once there is one, and how a row
    /// is added from a take before then.
    private var replacementsFootnote: String {
        model.learnedCount > 0
            ? "Remove a learned row and its pair goes on Never learn."
            : "Also added from a take: select the heard words, choose Always write as."
    }

    private var model: VocabularyModel {
        appState.vocabulary
    }

    /// Saves an edit; a saved edit clears the last refusal.
    private func apply(_ edits: [DictionaryRows.Edit]) {
        refusal = nil
        model.apply(edits)
    }
}
