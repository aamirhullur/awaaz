import SwiftUI

/// A profile's apps as a card list of icon, name and bundle id. Add an app... under it opens the
/// same chooser as the page header; the selected or hovered row shows Remove, and Delete removes
/// the selected one while the list has focus.
struct ProfileAppsTable: View {
    let bundleIDs: [String]
    /// Saves the new list at once.
    let change: ([String]) -> Void
    @State private var selection: String?
    @State private var hovered: String?
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            VStack(spacing: 0) {
                if apps.isEmpty {
                    AwaazEmptyState(
                        title: "No apps yet", message: "Add the apps this profile is for.",
                        symbol: Brand.Symbol.apps)
                } else {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                        if index > 0 {
                            AwaazCardDivider()
                        }
                        row(app)
                    }
                }
            }
            .awaazCardSurface()
            .focusable(!apps.isEmpty)
            .onDeleteCommand {
                if let selection {
                    remove(selection)
                }
            }
            .onMoveCommand(perform: move)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("apps.profileApps")
            Button("Add an app...", systemImage: Brand.Symbol.add) {
                choosing = true
            }
            .buttonStyle(.awaazSmall)
            .accessibilityIdentifier("apps.profileApps.add")
        }
        .sheet(isPresented: $choosing) {
            AppChooserSheet(
                title: "Add an app to this profile",
                message: "Dictation in it then reads the way this profile says.",
                excluded: Set(bundleIDs), identifier: "apps.profileApps.addApp"
            ) { bundleID, _ in
                guard !bundleIDs.contains(bundleID) else { return }
                change(bundleIDs + [bundleID])
                selection = bundleID
            }
        }
    }

    private var apps: [ProfileApp] {
        bundleIDs.map(ProfileApp.init(bundleID:))
    }

    private func row(_ app: ProfileApp) -> some View {
        let isSelected = selection == app.id
        let shows = isSelected || hovered == app.id
        return HStack(spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            SmallAppIcon(image: app.icon)
            Text(app.name)
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
                .frame(minWidth: Brand.Window.tableHistoryLeadingColumnWidth, alignment: .leading)
            Text(app.bundleID)
                .font(Brand.Font.monoMeta)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Remove", systemImage: Brand.Symbol.removeRow) { remove(app.id) }
                .buttonStyle(.awaazIcon)
                .help("Remove \(app.name) from this profile")
                .opacity(shows ? 1 : 0)
                .allowsHitTesting(shows)
                .accessibilityIdentifier("apps.profileApps.row.\(app.bundleID).remove")
        }
        .padding(.leading, Brand.Card.rowPadding)
        .padding(.trailing, Brand.Spacing.xs)
        .frame(minHeight: Brand.Window.dictionaryRowHeight)
        .background(AwaazRowBackground(isSelected: isSelected, isHovered: hovered == app.id))
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                hovered = app.id
            } else if hovered == app.id {
                hovered = nil
            }
        }
        .onTapGesture { selection = app.id }
        .contextMenu {
            Button("Remove") { remove(app.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(app.name), \(app.bundleID)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            Button("Remove") { remove(app.id) }
        }
        .accessibilityIdentifier("apps.profileApps.row.\(app.bundleID)")
    }

    private func move(_ direction: MoveCommandDirection) {
        let ids = apps.map(\.id)
        guard !ids.isEmpty else { return }
        let index = ids.firstIndex { $0 == selection }
        switch direction {
        case .up: selection = ids[index.map { max($0 - 1, 0) } ?? ids.count - 1]
        case .down: selection = ids[index.map { min($0 + 1, ids.count - 1) } ?? 0]
        default: break
        }
    }

    private func remove(_ bundleID: String) {
        change(bundleIDs.filter { $0 != bundleID })
        if selection == bundleID {
            selection = nil
        }
    }
}
