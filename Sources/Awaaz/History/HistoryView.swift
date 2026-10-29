import AppKit
import AwaazCore
import SwiftUI

/// The Takes page as a journal: the shown day as the
/// header's title with the day's numbers under it and the filter and the search beside it,
/// then every take in one column, newest first, day after day. The one selected take is open
/// where it sits, with its text, what it heard, playback and actions; several selected takes
/// get a bar of commands at the bottom.
struct HistoryView: View {
    @Bindable var model: HistoryModel
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playback = AudioPlayback()
    @State private var confirmingDelete = false
    /// The take whose Copy reads Copied, for `Brand.Timing.copiedHold` after a copy.
    @State private var copiedTake: HistoryRow.ID?
    @State private var copiedReset: Task<Void, Never>?
    /// The rows on screen and when the list leads the shown day again: written on every row
    /// that scrolls in or out, and read by nothing drawn, so not state the page redraws for.
    @State private var scrolling = Scrolling()
    /// Whether the list has the keyboard focus. It takes it when the page opens, so with
    /// keyboard navigation on in System Settings the arrow keys move through the takes, and the
    /// focus ring is not on the header's first arrow.
    @FocusState private var listFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HistoryJournalHeader(model: model)
            if model.hasTakes {
                journal
            } else {
                HistoryEmptyView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .defaultFocus($listFocused, true)
        .task { opened() }
        .onChange(of: model.hasTakes) { opened() }
        .onChange(of: model.selection) { playback.stop() }
        // The page goes whenever another is shown; its undo stays until the window closes.
        .onDisappear { playback.stop() }
        .awaazConfirmation(
            Self.deleteConfirmation(count: model.selection.count), isPresented: $confirmingDelete
        ) {
            delete(model.selection)
        }
    }

    // MARK: Journal

    /// A List for its selection, keys, row motion and accessibility, drawn as the journal: no
    /// separators, no highlight of its own, each row washing itself.
    private var journal: some View {
        ScrollViewReader { proxy in
            List(selection: $model.selection) {
                // Day headings are rows, not section headers: a plain List pins a section's
                // header and rules it off, which the journal's day names are not.
                ForEach(model.sections) { section in
                    Group {
                        if section.day != model.sections.first?.day {
                            dayHeading(section)
                                .id(section.day)
                                .selectionDisabled()
                        }
                        rows(of: section)
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(
                        EdgeInsets(top: 0, leading: Self.inset, bottom: 0, trailing: Self.inset))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, Brand.Spacing.sm, for: .scrollContent)
            .background { ListSelectionHighlightOff() }
            .environment(\.defaultMinListRowHeight, Brand.Journal.quietHeight)
            .accessibilityIdentifier("takes.list")
            .focused($listFocused)
            // The list plays AppKit's own row removal and insertion inside an animated
            // transaction, sliding the rows below over its own duration whatever the curve.
            // Nothing slides under Reduce motion, so there the rows close up and open at once.
            .transaction { transaction in
                if reduceMotion { transaction.animation = nil }
            }
            .onChange(of: model.scrollRequest) { _, request in
                scroll(proxy, to: request)
            }
            .onDeleteCommand { requestDelete() }
            .onExitCommand { model.selection = [] }
        }
        .overlay(alignment: .bottom) {
            if model.selection.count > 1 {
                HistorySelectionBar(
                    count: model.selection.count, copy: copySelection,
                    export: { export(model.selection) }, delete: requestDelete
                )
                .padding(.bottom, Brand.Journal.selectionBarBottom)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let error = model.error {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(2)
                    .padding(Brand.Spacing.sm)
            }
        }
    }

    /// A later day's name and take count over its takes. The newest day has none, the page's
    /// header naming it already.
    private func dayHeading(_ section: HistorySection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            Text(section.title)
                .font(Brand.Journal.dayHeading)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(section.rows.count == 1 ? "1 take" : "\(section.rows.count) takes")
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
        .padding(.leading, Brand.Journal.rowPadding)
        .padding(.top, Brand.Spacing.md)
        .padding(.bottom, Brand.Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func rows(of section: HistorySection) -> some View {
        if section.rows.isEmpty {
            HistoryEmptyDayRow(model: model)
                .padding(.horizontal, Brand.Journal.rowPadding)
                .id(Self.top(of: section.day))
        }
        let entries = model.entries(of: section)
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            switch entry {
            case .take(let row):
                HistoryRowView(
                    row: row, model: model, playback: playback,
                    display: display(of: row, at: index, in: entries),
                    showsCopied: copiedTake == row.id,
                    copy: { copy(row.finalText, of: row.id) }, delete: { delete([row.id]) }
                )
                .tag(row.id)
                .id(row.id)
                .onAppear {
                    rowVisibility(row.id, isVisible: true)
                    if row.id == model.filteredRows.last?.id { model.loadOlder() }
                }
                .onDisappear { rowVisibility(row.id, isVisible: false) }
                .contextMenu { menu(for: row) }
            case .quiet(let gap):
                HistoryQuietRow(gap: gap)
                    .selectionDisabled()
            }
        }
    }

    /// Open for the one selected take; washed for one of several, joined to a selected
    /// neighbour of its own day with nothing between them.
    private func display(
        of row: HistoryRow, at index: Int, in entries: [HistoryEntry]
    ) -> HistoryRowView.Display {
        guard model.selection.contains(row.id) else { return .plain }
        guard model.selection.count > 1 else { return .open }
        func isSelected(_ index: Int) -> Bool {
            guard entries.indices.contains(index), let row = entries[index].row else {
                return false
            }
            return model.selection.contains(row.id)
        }
        return .selected(joinsAbove: isSelected(index - 1), joinsBelow: isSelected(index + 1))
    }

    @ViewBuilder private func menu(for row: HistoryRow) -> some View {
        Button("Copy") { copy(row.finalText, of: row.id) }
        Button("Copy Raw Transcript") { copy(row.rawText, of: row.id) }
        if row.didNotLand {
            Button("Paste Again") {
                Task { await model.pasteAgain(row.id) }
            }
            .disabled(model.pastingAgain != nil)
        }
        Button("Export...") { export(row) }
        Button("Open \(model.profile(for: row).name) Profile in Apps") {
            appState.openProfile(of: row)
        }
        Divider()
        Button("Delete", role: .destructive) { delete([row.id]) }
    }

    /// The scroll target of a day without takes: its empty line.
    private static func top(of day: Date) -> String {
        "empty.\(day.timeIntervalSinceReferenceDate)"
    }

    /// The list's rows sit this far from the page's sides, so a row's content, inside its own
    /// padding, lines up with the header.
    private static let inset =
        Brand.Window.pageMargin - Brand.Journal.rowPadding - Brand.Window.listMargin

    // MARK: Behaviour

    /// The window opens on the newest take's day with no take open, once there are takes to
    /// show.
    private func opened() {
        guard model.hasTakes, model.selection.isEmpty else { return }
        model.showNewest()
        if let offset = AppState.historyDayOffsetAtLaunch {
            model.showDay(offsetBy: offset)
        }
    }

    /// Scrolling the list past a day header moves the shown day to that day.
    private func rowVisibility(_ id: HistoryRow.ID, isVisible: Bool) {
        if isVisible {
            scrolling.visibleRows.insert(id)
        } else {
            scrolling.visibleRows.remove(id)
        }
        guard Date.now > scrolling.listLeadsAfter,
            let top = model.filteredRows.first(where: { scrolling.visibleRows.contains($0.id) })
        else { return }
        model.show(day: top.startedAt, scroll: false)
    }

    private func scroll(_ proxy: ScrollViewProxy, to request: HistoryScrollRequest?) {
        guard let request else { return }
        scrolling.listLeadsAfter = .now.addingTimeInterval(Self.scrollSettle)
        // Never animated, even when a day change asked for it: a long animated scroll would drag
        // the shown day through every day in between.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            switch request {
            case .day(let day):
                // The newest day has no heading; its first row, or its empty line, is its top.
                if day == model.sections.first?.day {
                    if let first = model.sections.first?.rows.first {
                        proxy.scrollTo(first.id, anchor: .top)
                    } else {
                        proxy.scrollTo(Self.top(of: day), anchor: .top)
                    }
                } else {
                    proxy.scrollTo(day, anchor: .top)
                }
            case .take(let id):
                proxy.scrollTo(id, anchor: .center)
            }
        }
        model.scrollRequest = nil
    }

    private func requestDelete() {
        guard !model.selection.isEmpty else { return }
        if model.selection.count > 1 {
            confirmingDelete = true
        } else {
            delete(model.selection)
        }
    }

    /// Deletes at once; Edit, Undo puts the takes back, selected, until the window closes. Both
    /// run in the row change motion, so the list plays its own row removal and insertion.
    private func delete(_ ids: Set<HistoryRow.ID>) {
        playback.stop()
        let animation = Brand.Motion.animation(
            Brand.Motion.rowChange, Brand.Motion.Reduced.rowChange, reduceMotion: reduceMotion)
        let removed = withAnimation(animation) { model.delete(ids: ids) }
        guard !removed.isEmpty else { return }
        undoManager?.registerUndo(withTarget: model) { model in
            withAnimation(animation) { model.restore(removed) }
        }
        undoManager?.setActionName(removed.count == 1 ? "Delete Take" : "Delete Takes")
    }

    /// Copies `text`, and the Copy of `take` reads Copied for a moment, whichever way the copy
    /// was asked for: the symbol replace is a fade, so it plays under Reduce Motion too.
    private func copy(_ text: String, of take: HistoryRow.ID?) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        withAnimation(Brand.Motion.fade) { copiedTake = take }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { copiedTake = nil }
        }
    }

    /// Copies the selected takes, oldest first, a blank line between them.
    private func copySelection() {
        copy(model.selectedRows.map(\.finalText).joined(separator: "\n\n"), of: nil)
    }

    /// Exports the take the context menu opened on, or the whole selection when it is part of
    /// it. Export left the toolbar on 2026-09-24: a per take export beside Copy and Replay read
    /// as a share button; everything at once is on the Privacy page.
    private func export(_ row: HistoryRow) {
        export(model.selection.contains(row.id) ? model.selection : [row.id])
    }

    /// Exports `ids` in the list's order into a folder the person picks.
    private func export(_ ids: Set<HistoryRow.ID>) {
        guard let folder = ExportPanel.chooseFolder() else { return }
        model.export(ids: model.filteredRows.map(\.id).filter { ids.contains($0) }, to: folder)
    }

    /// What deleting several selected takes asks first.
    static func deleteConfirmation(count: Int) -> AwaazConfirmation {
        AwaazConfirmation(
            title: "Delete \(count) takes?",
            message:
                "Their text and audio are removed. Undo puts them back until the window closes.",
            confirmTitle: "Delete", identifier: "takes.delete.sheet")
    }

    /// Seconds after a scroll the header asked for, before the list leads again.
    private static let scrollSettle: TimeInterval = 0.8

    /// What the list's scrolling keeps between updates.
    private final class Scrolling {
        var visibleRows: Set<HistoryRow.ID> = []
        /// Until when the list's own scrolling does not move the shown day, after the header
        /// scrolled the list.
        var listLeadsAfter = Date.distantPast
    }
}

extension AppState {
    /// Opens the Apps page on the writing profile `row`'s app resolves to.
    func openProfile(of row: HistoryRow) {
        appsProfileID = history.profile(for: row).id
        page = .apps
    }
}
