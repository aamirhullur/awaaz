import AwaazCore
import AwaazStore
import SwiftUI

// ADR 0011 D210
struct DictionaryPage: View {
    @Environment(AppState.self) private var appState
    @State private var wordSheet: DictionaryWordSheet.Request?
    @State private var refusal: String?
    @State private var removingAllLearned: RemoveAllLearnedQuestion?
    @State private var removeAllIsShort = false

    // ADR 0013 D402
    init(removingAllLearned learnedCount: Int? = nil) {
        _removingAllLearned = State(initialValue: learnedCount.map(RemoveAllLearnedQuestion.init))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    DictionaryHeader(model: model, defaults: appState.defaults, add: add)
                    sections
                }
                .padding(.horizontal, Brand.Window.pageMargin)
                .padding(.top, Brand.PageHeader.top)
                .padding(.bottom, Brand.Window.pageMargin)
            }
            // ADR 0011 D204
            .onChange(of: model.scrollRequest) { _, row in
                guard let row else { return }
                proxy.scrollTo(row)
                model.scrollRequest = nil
            }
        }
        .disabled(model.store == nil)
        .flavorTitle(Page.dictionary.title)
        .sheet(item: $wordSheet) { request in
            DictionaryWordSheet(
                request: request,
                rows: request.kind == .snippet ? model.snippetRows : model.replacementRows,
                save: apply)
        }
        // ADR 0009 D56
        .onAppear {
            model.sort = .load(from: appState.defaults)
            model.reload()
        }
    }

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
                },
                reveal: { model.scrollRequest = $0 })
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
                },
                reveal: { model.scrollRequest = $0 })
        case .neverLearn:
            NeverLearnTable(
                pairs: model.shownNeverLearn,
                remove: { pair in
                    refusal = nil
                    model.removeNeverLearn(pair)
                },
                reveal: { model.scrollRequest = $0 })
        }
    }

    // ADR 0011 D211
    private func add() {
        if model.tab == .learned {
            model.tab = .all
        }
        model.filter = .all
        wordSheet = .init(kind: model.tab == .snippets ? .snippet : .replacement, row: nil)
    }

    // ADR 0009 D57
    private var removeAllLearnedButton: some View {
        // ADR 0011 D212
        Button(removeAllIsShort ? "Remove All..." : "Remove All Learned Words...") {
            removingAllLearned = RemoveAllLearnedQuestion(learnedCount: model.learnedCount)
        }
        .accessibilityLabel("Remove All Learned Words...")
        .buttonStyle(.awaazSmallDestructive)
        .help("Remove every word learned from your fixes")
        .disabled(model.learnedCount == 0)
        .accessibilityIdentifier("dictionary.removeAllLearned")
        .awaazConfirmation(
            item: $removingAllLearned,
            confirmation: { Self.removeAllLearnedConfirmation(learnedCount: $0.learnedCount) }
        ) { _ in
            refusal = nil
            model.tab = .all
            model.removeAllLearned()
        }
    }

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

    struct RemoveAllLearnedQuestion: Hashable, Identifiable {
        let learnedCount: Int

        var id: Self { self }
    }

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

    private var replacementsFootnote: String {
        model.learnedCount > 0
            ? "Remove a learned row and its pair goes on Never learn."
            : "Also added from a take: select the heard words, choose Always write as."
    }

    private var model: VocabularyModel {
        appState.vocabulary
    }

    private func apply(_ edits: [DictionaryRows.Edit]) {
        refusal = nil
        model.apply(edits)
    }
}
