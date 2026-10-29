import AppKit
import SwiftUI

/// Add an app, as a sheet: a search field over the apps open now and the rest installed on this
/// Mac, each with its icon, name and bundle id, in a card. A click selects, a double click or
/// Return adds; the arrow keys move the selection from the search field. Choose Other... opens
/// the file panel for an app outside the usual folders. An app `marked` lists reads so at its
/// end, and one in `excluded` cannot be picked again.
struct AppChooserSheet: View {
    let title: String
    let message: String
    /// Apps that cannot be added again, such as the ones the profile lists; they read Added.
    var excluded: Set<String> = []
    /// What a row reads at its end for an app that already has a place, such as Has a profile.
    var marked: [String: String] = [:]
    /// The identifier prefix, such as `apps.addApp`.
    let identifier: String
    /// The apps to offer, read from this Mac unless the offscreen UI tests hand in their own.
    var catalog: AppCatalog.Source = .system
    let choose: (_ bundleID: String, _ name: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var running: [AppCatalog.Entry] = []
    @State private var installed: [AppCatalog.Entry] = []
    @State private var loaded = false
    @State private var selection: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        AwaazSheet(
            title: title, message: Text(message), width: Brand.Sheet.wideWidth,
            identifier: "\(identifier).sheet",
            action: .init(
                title: "Add", isEnabled: selectedEntry != nil,
                identifier: "\(identifier).confirm", perform: confirm),
            cancel: { dismiss() }
        ) {
            VStack(alignment: .leading, spacing: Brand.Spacing.md) {
                search
                list
            }
        } leading: {
            Button("Choose Other...", action: chooseOther)
                .buttonStyle(.awaaz)
                .accessibilityIdentifier("\(identifier).chooseOther")
        }
        .task {
            switch catalog {
            case .system:
                running = AppCatalog.runningApps()
                installed = await Task.detached(priority: .userInitiated) {
                    AppCatalog.installedApps()
                }.value
            case .fixed(let fixedRunning, let fixedInstalled):
                running = fixedRunning
                installed = fixedInstalled
            }
            loaded = true
        }
        .onAppear { searchFocused = true }
    }

    private var search: some View {
        HStack(spacing: Brand.Spacing.sm) {
            Image(systemName: Brand.Symbol.search)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            TextField("Search apps", text: $query, prompt: Text("Search apps"))
                .focused($searchFocused)
                .textFieldStyle(.plain)
                .onKeyPress(.downArrow) {
                    move(by: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    move(by: -1)
                    return .handled
                }
                .accessibilityIdentifier("\(identifier).search")
        }
        .awaazField(focused: searchFocused)
    }

    private var sections: AppCatalog.Sections {
        AppCatalog.sections(running: running, installed: installed, query: query)
    }

    @ViewBuilder private var list: some View {
        let sections = sections
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if sections.isEmpty {
                        AwaazEmptyState(
                            title: loaded ? "No apps match" : "Looking for apps",
                            message: loaded ? "Try another name, or Choose Other..." : nil,
                            symbol: Brand.Symbol.search)
                    } else {
                        section("Open now", sections.running)
                        section("On this Mac", sections.installed)
                    }
                }
                .padding(.vertical, Brand.Spacing.xs)
            }
            .frame(height: Brand.Sheet.listHeight)
            .awaazCardSurface()
            .onChange(of: selection) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
        .accessibilityIdentifier("\(identifier).list")
    }

    @ViewBuilder private func section(_ title: String, _ entries: [AppCatalog.Entry]) -> some View {
        if !entries.isEmpty {
            Text(title)
                .font(Brand.Card.columnHead)
                .tracking(Brand.Card.columnHeadTracking)
                .textCase(.uppercase)
                .foregroundStyle(Brand.Color.textTertiary)
                .padding(.horizontal, Brand.Card.rowPadding)
                .padding(.top, Brand.Spacing.sm)
                .padding(.bottom, Brand.Spacing.xs)
                .accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in
                row(entry)
                    .id(entry.id)
            }
        }
    }

    private func row(_ entry: AppCatalog.Entry) -> some View {
        let isExcluded = excluded.contains(entry.bundleID)
        let isSelected = selection == entry.id
        let note = isExcluded ? "Added" : marked[entry.bundleID]
        return HStack(spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            AppIconImage(bundleID: entry.bundleID, url: entry.url)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.name)
                    .font(Brand.Font.settingsBody)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(entry.bundleID)
                    .font(Brand.Font.monoMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: Brand.Spacing.sm)
            if let note {
                Text(note)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Spacing.xs + Brand.Spacing.xxs)
        .frame(minHeight: Brand.Sheet.appRowHeight)
        .background(AwaazRowBackground(isSelected: isSelected, isHovered: false))
        .contentShape(Rectangle())
        .opacity(isExcluded ? Brand.Control.disabledOpacity : 1)
        .onTapGesture {
            guard !isExcluded else { return }
            selection = entry.id
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard !isExcluded else { return }
                selection = entry.id
                confirm()
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.map { "\(entry.name), \($0)" } ?? entry.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            guard !isExcluded else { return }
            selection = entry.id
        }
        .accessibilityIdentifier("\(identifier).row.\(entry.bundleID)")
    }

    private var selectedEntry: AppCatalog.Entry? {
        sections.all.first { $0.id == selection && !excluded.contains($0.bundleID) }
    }

    /// Moves the selection through the apps that can be picked.
    private func move(by offset: Int) {
        let pickable = sections.all.filter { !excluded.contains($0.bundleID) }
        guard !pickable.isEmpty else { return }
        let index = pickable.firstIndex { $0.id == selection }
        let next =
            index.map { min(max($0 + offset, 0), pickable.count - 1) }
            ?? (offset > 0 ? 0 : pickable.count - 1)
        selection = pickable[next].id
    }

    private func confirm() {
        guard let entry = selectedEntry else { return }
        dismiss()
        choose(entry.bundleID, entry.name)
    }

    /// The file panel, for an app outside the usual folders.
    private func chooseOther() {
        guard let app = AppPicker.pick(), !excluded.contains(app.bundleID) else { return }
        dismiss()
        choose(app.bundleID, app.name)
    }
}

/// An app's icon at the chooser's size, read from its bundle when it is known, else by id.
private struct AppIconImage: View {
    let bundleID: String
    let url: URL?

    var body: some View {
        Group {
            if let image = url.map({
                NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false))
            })
                ?? AppIconLookup.icon(for: bundleID)
            {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                    .fill(Brand.Color.separator)
            }
        }
        .frame(width: Brand.Sheet.appIconSize, height: Brand.Sheet.appIconSize)
        .accessibilityHidden(true)
    }
}
