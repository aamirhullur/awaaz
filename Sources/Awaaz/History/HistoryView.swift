import AppKit
import AwaazCore
import SwiftUI

struct HistoryView: View {
    @Bindable var model: HistoryModel
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playback = AudioPlayback()
    @State private var deleting: DeleteQuestion?
    @State private var copiedTake: HistoryRow.ID?
    @State private var copiedReset: Task<Void, Never>?
    // ADR 0011 D154
    @State private var scrolling = Scrolling()
    // ADR 0011 D155
    @FocusState private var listFocused: Bool

    // ADR 0013 D402
    init(model: HistoryModel, deletingSelection: Bool = false) {
        self.model = model
        _deleting = State(
            initialValue: deletingSelection ? DeleteQuestion(ids: model.selection) : nil)
    }

    static var variant = 0
    static var built = 0

    enum Item: Identifiable {
        case heading(HistorySection)
        case empty(HistorySection)
        case entry(HistoryEntry, Int, [HistoryEntry])

        var id: String {
            switch self {
            case .heading(let section): "day.\(section.day.timeIntervalSinceReferenceDate)"
            case .empty(let section): "empty.\(section.day.timeIntervalSinceReferenceDate)"
            case .entry(let entry, _, _): entry.id
            }
        }

        var row: HistoryRow? {
            if case .entry(let entry, _, _) = self { entry.row } else { nil }
        }
    }

    private static let nobody = UUID()

    private var items: [Item] {
        var items: [Item] = []
        for section in model.sections {
            if section.day != model.sections.first?.day { items.append(.heading(section)) }
            if section.rows.isEmpty { items.append(.empty(section)) }
            let entries = model.entries(of: section)
            for (index, entry) in entries.enumerated() {
                items.append(.entry(entry, index, entries))
            }
        }
        return items
    }

    private var flat: some View {
        ForEach(items) { item in
            let _ = Self.built += 1
            VStack(spacing: 0) {
                switch item {
                case .heading(let section): dayHeading(section)
                case .empty: HistoryEmptyDayRow(model: model)
                case .entry(let entry, let index, let entries):
                    plain(entry, at: index, in: entries)
                }
            }
            .tag(item.row?.id ?? Self.nobody)
            .selectionDisabled(item.row == nil)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(
                EdgeInsets(top: 0, leading: Self.inset, bottom: 0, trailing: Self.inset))
        }
    }

    @ViewBuilder private func plain(
        _ entry: HistoryEntry, at index: Int, in entries: [HistoryEntry]
    ) -> some View {
        switch entry {
        case .take(let row):
            HistoryRowView(
                row: row, model: model, playback: playback,
                display: display(of: row, at: index, in: entries),
                showsCopied: copiedTake == row.id,
                copy: { copy(row.finalText, of: row.id) }, delete: { delete([row.id]) }
            )
            .onAppear {
                rowVisibility(row.id, isVisible: true)
                if row.id == model.filteredRows.last?.id { model.loadOlder() }
            }
            .onDisappear { rowVisibility(row.id, isVisible: false) }
        case .quiet(let gap):
            HistoryQuietRow(gap: gap)
        }
    }

    @ViewBuilder private func variedRows(of section: HistorySection) -> some View {
        let entries = model.entries(of: section)
        if Self.variant == 1 {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let _ = Self.built += 1
                switch entry {
                case .take(let row): plain(entry, at: index, in: entries).tag(row.id)
                case .quiet: plain(entry, at: index, in: entries).selectionDisabled()
                }
            }
        } else {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let _ = Self.built += 1
                VStack(spacing: 0) { plain(entry, at: index, in: entries) }
                    .tag(entry.row?.id ?? Self.nobody)
                    .selectionDisabled(entry.row == nil)
                    .contextMenu { if let row = entry.row { menu(for: row) } }
            }
        }
    }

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
        // ADR 0011 D156
        .onDisappear { playback.stop() }
        .awaazConfirmation(
            item: $deleting, confirmation: { Self.deleteConfirmation(count: $0.ids.count) },
            confirm: { delete($0.ids) }
        )
    }

    // ADR 0011 D157
    private var journal: some View {
        ScrollViewReader { proxy in
            List(selection: $model.selection) {
                if Self.variant == 3 { flat }
                // ADR 0011 D158
                ForEach(Self.variant == 3 ? [] : model.sections) { section in
                    Group {
                        if section.day != model.sections.first?.day {
                            dayHeading(section)
                                .id(section.day)
                                .selectionDisabled()
                        }
                        if Self.variant == 0 {
                            rows(of: section)
                        } else {
                            variedRows(of: section)
                        }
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
            .background { ListScrollWatch(scrolled: listScrolled) }
            .environment(\.defaultMinListRowHeight, Brand.Journal.quietHeight)
            .accessibilityIdentifier("takes.list")
            .focused($listFocused)
            // ADR 0011 D159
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

    // ADR 0011 D160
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
            let _ = Self.built += 1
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
            Button("Paste Again") { model.startPasteAgain(row.id) }
                .disabled(model.pastingAgain != nil)
        }
        Button("Export...") { export(row) }
        Divider()
        Button("Delete", role: .destructive) { delete([row.id]) }
    }

    private static func top(of day: Date) -> String {
        "empty.\(day.timeIntervalSinceReferenceDate)"
    }

    private static let inset =
        Brand.Window.pageMargin - Brand.Journal.rowPadding - Brand.Window.listMargin

    private func opened() {
        guard model.hasTakes, model.selection.isEmpty else { return }
        model.showNewest()
        if let offset = AppState.historyDayOffsetAtLaunch {
            model.showDay(offsetBy: offset)
        }
    }

    private func rowVisibility(_ id: HistoryRow.ID, isVisible: Bool) {
        let top = scrolling.days.row(id, isVisible: isVisible, in: model.filteredRows)
        if let top { model.show(day: top.startedAt, scroll: false) }
    }

    private func listScrolled() {
        if let top = scrolling.days.listScrolled(in: model.filteredRows) {
            model.show(day: top.startedAt, scroll: false)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to request: HistoryScrollRequest?) {
        guard let request else { return }
        scrolling.days.headerScrolled()
        // ADR 0011 D161
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            switch request {
            case .day(let day):
                // ADR 0011 D162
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
            deleting = DeleteQuestion(ids: model.selection)
        } else {
            delete(model.selection)
        }
    }

    // ADR 0011 D163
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

    // ADR 0011 D164
    private func copy(_ text: String, of take: HistoryRow.ID?) {
        Clipboard.copy(text)
        withAnimation(Brand.Motion.fade) { copiedTake = take }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { copiedTake = nil }
        }
    }

    private func copySelection() {
        copy(model.selectedRows.map(\.finalText).joined(separator: "\n\n"), of: nil)
    }

    // ADR 0011 D165
    private func export(_ row: HistoryRow) {
        export(model.selection.contains(row.id) ? model.selection : [row.id])
    }

    private func export(_ ids: Set<HistoryRow.ID>) {
        ExportPanel.chooseFolder { [model] folder in
            model.export(ids: model.filteredRows.map(\.id).filter { ids.contains($0) }, to: folder)
        }
    }

    static func deleteConfirmation(count: Int) -> AwaazConfirmation {
        AwaazConfirmation(
            title: "Delete \(count) takes?",
            message:
                "Their text and audio are removed. Undo puts them back until the window closes.",
            confirmTitle: "Delete", identifier: "takes.delete.sheet")
    }

    struct DeleteQuestion: Hashable, Identifiable {
        let ids: Set<HistoryRow.ID>

        var id: Self { self }
    }

    // ADR 0011 D166
    private final class Scrolling {
        var days = DayTracker()
    }
}
