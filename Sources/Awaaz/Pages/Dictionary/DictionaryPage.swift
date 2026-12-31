import AwaazCore
import AwaazStore
import SwiftUI

// ADR 0011 D210
struct DictionaryPage: View {
    @Environment(AppState.self) private var appState
    @State private var wordSheet: DictionaryWordSheet.Request?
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
                save: model.apply)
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
                appState.coordinator.learning.undoLearned(spoken: latest.heard)
            }
            DictionaryTabBar(
                selection: Bindable(model).tab, count: { model.tabCounts[$0] ?? 0 }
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
            if let error = model.error {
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
            DictionaryList(
                title: "Replacements", footnote: replacementsFootnote,
                columns: .init(heard: "Heard", written: "Written as", trailing: "Source"),
                items: model.shownReplacements, identifier: "dictionary.replacements",
                emptyTitle: emptyTitle, emptyMessage: emptyMessage, line: replacementLine,
                edit: { row in wordSheet = .init(kind: .replacement, row: row) },
                remove: { row in
                    model.apply(DictionaryRows.removal(of: row, neverLearn: row.isLearned))
                },
                reveal: reveal)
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
            DictionaryList(
                title: "Snippets", columns: .init(heard: "Say", written: "Expands to"),
                items: model.shownSnippets, identifier: "dictionary.snippets",
                emptyTitle: model.isSearching ? "No matches" : "No snippets yet",
                emptyMessage: model.isSearching
                    ? "Nothing said or expanded matches."
                    : "Say a few words and awaaz types a longer text in their place.",
                line: { row in
                    .init(
                        key: row.id, heard: row.heard, written: row.written,
                        removalHelp: "Remove it from the dictionary")
                },
                edit: { row in wordSheet = .init(kind: .snippet, row: row) },
                remove: { row in model.apply([.removeSnippet(trigger: row.heard)]) },
                reveal: reveal)
        case .neverLearn:
            // ADR 0009 D61
            DictionaryList(
                title: "Never learn",
                footnote: "Adding the pair yourself, here or with Always write as, takes it off.",
                columns: .init(heard: "Heard", written: "Never change to", trailing: "Why"),
                items: model.shownNeverLearn.map(NeverLearnLine.init),
                identifier: "dictionary.neverLearn", emptyTitle: "Nothing on Never learn",
                emptyMessage: "A learned word you remove, or undo twice, waits here.",
                line: { item in
                    .init(
                        key: "\(item.pair.heard).\(item.pair.written)", heard: item.pair.heard,
                        written: item.pair.written,
                        trailing: .init(text: DictionaryRows.why(item.pair)),
                        removalHelp: "Remove the pair, so it can be learned again")
                },
                remove: { item in model.removeNeverLearn(item.pair) },
                reveal: reveal)
        }
    }

    private func replacementLine(_ row: DictionaryRow) -> DictionaryListRow.Line {
        let source = DictionaryRows.source(row) ?? ""
        return .init(
            key: row.id, heard: row.isWord ? nil : row.heard, written: row.written,
            trailing: .init(
                text: source,
                help: DictionaryRows.fired(row).map { "\(source). \($0)." } ?? source,
                emphasized: row.isLearned),
            removalTitle: row.isLearned ? "Remove and Never Learn" : "Remove",
            removalHelp: row.isLearned
                ? "Remove it, and never learn this pair again" : "Remove it from the dictionary")
    }

    private func reveal(_ row: String) {
        model.scrollRequest = row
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
}

struct NeverLearnLine: Identifiable {
    let pair: NeverLearnPair

    // ADR 0011 D204
    var id: String { "\(pair.heard)\n\(pair.written)" }
}
