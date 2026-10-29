import AwaazAudio
import AwaazCore
import SwiftUI

/// The Microphone group: follow the system default, or rank the devices by dragging them.
struct SettingsMicrophoneSection: View {
    @Environment(AppState.self) private var appState
    @State private var devices: [AudioDevice] = []

    var body: some View {
        AwaazCard {
            SettingToggle(
                "Use the system default",
                detail:
                    "Follow whatever macOS picks, but over a Bluetooth headset hear with the Mac's own microphone, which is clearer. Off, the list below is the order of preference.",
                isOn: useSystemDefault
            )
            .accessibilityIdentifier("settings.microphone.useSystemDefault")
            AwaazCardDivider()
            // A List inside the card, for drag to reorder and the arrow keys; its own
            // background and separators give way to the card's.
            List {
                ForEach(Array(list.entries.enumerated()), id: \.element.id) { index, entry in
                    row(entry)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                AwaazCardDivider(inset: 0)
                            }
                        }
                        .opacity(followsSystem ? Brand.SettingsPane.followedOpacity : 1)
                        .disabled(followsSystem)
                        .moveDisabled(followsSystem)
                        .listRowInsets(
                            EdgeInsets(
                                top: 0, leading: Brand.Card.rowPadding, bottom: 0,
                                trailing: Brand.Card.rowPadding)
                        )
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .onMove { source, destination in
                    reorder(from: source, to: destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .environment(\.defaultMinListRowHeight, Brand.SettingsPane.microphoneRowHeight)
            .frame(
                height: CGFloat(max(list.entries.count, 1))
                    * Brand.SettingsPane.microphoneRowHeight
            )
            .accessibilityIdentifier("settings.microphone.list")
            AwaazCardDivider()
            SettingToggle(
                "Keep the microphone ready after a take",
                detail:
                    "Hears the moment before you press, so a first word is never cut. The microphone stays open for 5 minutes after each take, with its indicator on, and closes when the screen locks or the Mac sleeps. Never holds a Bluetooth headset open.",
                isOn: Binding(
                    get: { appState.settings.keepsMicrophoneReadyAfterTakes },
                    set: { appState.settings.keepsMicrophoneReadyAfterTakes = $0 })
            )
            .accessibilityIdentifier("settings.microphone.keepReady")
            AwaazCardDivider()
            otherAudioRows
        }
        .task {
            // The devices now, before the first change arrives, so the list never opens empty.
            devices = appState.microphones()
            for await inputs in appState.microphoneChanges() {
                devices = inputs
            }
        }
    }

    /// Whether other apps go quiet while dictating, and the apps that never do.
    @ViewBuilder private var otherAudioRows: some View {
        SettingToggle(
            "Mute other audio while dictating",
            detail:
                "A video or music on your speakers is heard as your words. Other apps go quiet while you dictate and come back when you stop. Never with headphones, and never VoiceOver.",
            isOn: Binding(
                get: { appState.settings.mutesOtherAudio },
                set: { appState.settings.mutesOtherAudio = $0 })
        )
        .accessibilityIdentifier("settings.microphone.mutesOtherAudio")
        if appState.settings.mutesOtherAudio {
            AwaazCardDivider()
            NeverMuteList()
        }
    }

    private var list: MicrophoneList {
        MicrophoneList(devices: devices, priority: appState.settings.microphonePriority)
    }

    private var followsSystem: Bool {
        appState.settings.microphonePriority.isEmpty
    }

    /// On while the list is empty. Turning it off seeds the list with the devices as they are
    /// now, the default first, so there is an order to edit.
    private var useSystemDefault: Binding<Bool> {
        Binding(
            get: { followsSystem },
            set: { on in
                appState.settings.microphonePriority = on ? [] : list.seededPriority
            })
    }

    private func row(_ entry: MicrophoneList.Entry) -> some View {
        let inUse = entry.isConnected && entry.uid == list.current?.uid
        return HStack(spacing: Brand.Spacing.md) {
            Image(systemName: Brand.Symbol.settingsMicrophone)
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(width: Brand.Window.factSymbolColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(entry.name)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(MicrophoneList.subtitle(for: entry, inUse: inUse))
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .lineLimit(1)
            Spacer(minLength: Brand.Spacing.sm)
            if inUse {
                SuccessLabel("Listening")
                    .font(Brand.Card.rowDetail)
            }
        }
        .frame(height: Brand.SettingsPane.microphoneRowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Move Up") { shift(entry.uid, by: -1) }
                .disabled(list.orderedUIDs.first == entry.uid)
            Button("Move Down") { shift(entry.uid, by: 1) }
                .disabled(list.orderedUIDs.last == entry.uid)
            if entry.isRanked, !entry.isConnected {
                Button("Forget") {
                    appState.settings.microphonePriority.removeAll { $0 == entry.uid }
                }
            }
        }
    }

    /// Drag to reorder: the whole list becomes the priority, the unranked devices included.
    private func reorder(from source: IndexSet, to destination: Int) {
        var ids = list.orderedUIDs
        ids.move(fromOffsets: source, toOffset: destination)
        appState.settings.microphonePriority = ids
    }

    private func shift(_ uid: String, by offset: Int) {
        var ids = list.orderedUIDs
        guard let index = ids.firstIndex(of: uid), ids.indices.contains(index + offset) else {
            return
        }
        ids.swapAt(index, index + offset)
        appState.settings.microphonePriority = ids
    }
}
