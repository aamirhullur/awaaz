import AppKit
import AwaazAudio
import AwaazCore
import SwiftUI

struct NeverMuteList: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appIcons) private var icons
    // ADR 0003 D2
    @State private var playing: [PlayingApp] = []
    // ADR 0003 D3
    @State private var browsers: Set<String> = []

    var body: some View {
        let _ = BenchCount.hit("NeverMuteList")
        VStack(spacing: 0) {
            SettingRow(
                "Never mute",
                detail: appState.settings.neverMute.isEmpty
                    ? "Add an app here to keep it playing while you dictate, such as a music player."
                    : "These keep playing while you dictate. On speakers they can be heard in the take."
            ) {
                addMenu
            }
            ForEach(appState.settings.neverMute, id: \.bundleID) { app in
                AwaazCardDivider()
                row(app)
            }
        }
        .task { await refresh() }
        .task(id: appState.settings.neverMute.map(\.bundleID)) {
            browsers = await Self.browsers(among: appState.settings.neverMute.map(\.bundleID)) {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
            }
        }
    }

    // ADR 0003 D3
    static func browsers(among ids: [String], at url: (String) -> URL?) async -> Set<String> {
        var found: Set<String> = []
        for id in ids where await Browsers.contains(id, at: url(id)) {
            found.insert(id)
        }
        return found
    }

    private var addMenu: some View {
        let listed = Set(appState.settings.neverMute.map(\.bundleID))
        let candidates = playing.filter { !listed.contains($0.bundleID) }
        return Menu("Add App") {
            if !candidates.isEmpty {
                Section("Playing now") {
                    ForEach(candidates, id: \.bundleID) { app in
                        Button(AppName.of(app.url)) {
                            add(app.bundleID, name: AppName.of(app.url))
                        }
                    }
                }
                Divider()
            }
            Button("Choose Other App...") {
                AppPicker.pick { add($0, name: $1) }
            }
        }
        .fixedSize()
        .onHover { inside in
            if inside { Task { await refresh() } }
        }
        .accessibilityIdentifier("settings.microphone.neverMute.add")
    }

    private func refresh() async {
        playing = await Task.detached { OtherAudioMuter.playingApps() }.value
    }

    private func row(_ app: AwaazCore.Settings.MuteException) -> some View {
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
        return HStack(spacing: Brand.Spacing.md) {
            SmallAppIcon(image: installed == nil ? nil : icons.icon(for: app.bundleID))
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(app.name)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                if let note = Self.note(
                    for: app.bundleID, installed: installed != nil,
                    isBrowser: browsers.contains(app.bundleID))
                {
                    Text(note)
                        .font(Brand.Card.rowDetail)
                        .foregroundStyle(Brand.Color.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Remove", systemImage: Brand.Symbol.removeRow) { remove(app.bundleID) }
                .buttonStyle(.awaazIcon)
                .help("Remove \(app.name), so it is muted too")
                .accessibilityLabel("Remove \(app.name) exception")
                .accessibilityIdentifier("settings.microphone.neverMute.\(app.bundleID).remove")
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Card.rowVerticalPadding)
        .accessibilityElement(children: .contain)
    }

    static func note(for bundleID: String, installed: Bool, isBrowser: Bool) -> String? {
        if !installed { return "Not on this Mac" }
        // ADR 0003 D3
        if isBrowser || Browsers.contains(bundleID) {
            return "Every tab keeps playing, videos too"
        }
        return nil
    }

    private func add(_ bundleID: String, name: String) {
        guard !appState.settings.neverMute.contains(where: { $0.bundleID == bundleID }) else {
            return
        }
        appState.settings.neverMute.append(
            AwaazCore.Settings.MuteException(bundleID: bundleID, name: name))
    }

    private func remove(_ bundleID: String) {
        appState.settings.neverMute.removeAll { $0.bundleID == bundleID }
    }
}
