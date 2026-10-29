import AppKit
import AwaazAudio
import AwaazCore
import SwiftUI

/// The apps that keep playing while a take mutes the others: one row each, removable, and an
/// Add App menu that offers what is playing now before the open panel.
struct NeverMuteList: View {
    @Environment(AppState.self) private var appState
    /// The apps playing audio, read when the list appears and again as the pointer reaches Add
    /// App, so the menu is current when it opens; asking the HAL takes 40 to 220 ms, too much
    /// to poll.
    @State private var playing: [PlayingApp] = []

    /// Browsers play every tab as one app, so an exception for one keeps its videos playing too.
    static let browsers = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "net.imput.helium",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "app.zen-browser.zen",
    ]

    var body: some View {
        VStack(spacing: 0) {
            SettingRow(
                "Never mute",
                detail: appState.settings.neverMute.isEmpty
                    ? "Every other app goes quiet. Add an app here to keep it playing, such as a call."
                    : "These keep playing while you dictate, and can be heard in the take."
            ) {
                addMenu
            }
            ForEach(appState.settings.neverMute, id: \.bundleID) { app in
                AwaazCardDivider()
                row(app)
            }
        }
        .task { await refresh() }
    }

    private var addMenu: some View {
        let listed = Set(appState.settings.neverMute.map(\.bundleID))
        let candidates = playing.filter { !listed.contains($0.bundleID) }
        return Menu("Add App") {
            if !candidates.isEmpty {
                Section("Playing now") {
                    ForEach(candidates, id: \.bundleID) { app in
                        Button(ProfileApp.displayName(of: app.url)) {
                            add(app.bundleID, name: ProfileApp.displayName(of: app.url))
                        }
                    }
                }
                Divider()
            }
            Button("Choose Other App...") {
                if let picked = AppPicker.pick() { add(picked.bundleID, name: picked.name) }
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
            SmallAppIcon(image: installed == nil ? nil : AppIconLookup.icon(for: app.bundleID))
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(app.name)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                if let note = Self.note(for: app.bundleID, installed: installed != nil) {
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

    /// The line under an app: that it is gone from this Mac, or that a browser keeps every tab.
    static func note(for bundleID: String, installed: Bool) -> String? {
        if !installed { return "Not on this Mac" }
        if browsers.contains(where: { bundleID.hasPrefix($0) }) {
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
