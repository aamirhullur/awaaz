import AppKit
import AwaazCore
import SwiftUI

/// The Privacy page: the promise once as the page header's title, the facts the app can show
/// about itself, and the two ways to leave, export everything and delete everything. The groups
/// are `AwaazCard`s, the same cards the Settings page and the Dictionary use.
struct PrivacyPage: View {
    @Environment(AppState.self) private var appState
    @State private var confirmingDeleteAll = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader(
                    "Nothing you say leaves this Mac",
                    subtitle: Text(
                        "What awaaz holds, where, and how to take it with you or get rid of it."))
                AwaazCard("Facts") {
                    fact(
                        "Network",
                        detail: Text(
                            "None. The app has no network entitlement and makes no connections."))
                    AwaazCardDivider()
                    fact("Data", detail: Text(storePath).font(Brand.Font.monoMeta)) {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([
                                appState.storeDirectory
                            ])
                        }
                        .buttonStyle(.awaazSmall)
                        .accessibilityIdentifier("privacy.showInFinder")
                    }
                    AwaazCardDivider()
                    fact("Encryption", detail: Text(encryption))
                    AwaazCardDivider()
                    fact("Kept", detail: Text(kept))
                    AwaazCardDivider()
                    fact("Your fixes", detail: Text(Self.fixesDetail))
                    AwaazCardDivider()
                    fact(
                        "Screen",
                        detail: Text(Self.screenDetail(pillCapturable: appState.pillInScreenshots)))
                }
                .padding(.top, Brand.Window.cardGap)
                AwaazCard("Leaving") {
                    SettingRow("Export everything", detail: Self.exportDetail) {
                        Button("Export All...", systemImage: Brand.Symbol.export, action: exportAll)
                            .buttonStyle(.awaaz)
                            .disabled(!appState.history.hasTakes)
                            .accessibilityIdentifier("privacy.exportAll")
                    }
                    AwaazCardDivider()
                    SettingRow("Delete everything", detail: Self.deleteDetail) {
                        deleteButton
                    }
                }
                .padding(.top, Brand.Window.cardGap)
                if let error = appState.history.error {
                    Text(error)
                        .font(Brand.Font.historyMeta)
                        .foregroundStyle(Brand.Color.danger)
                        .padding(.top, Brand.Spacing.sm)
                }
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            .padding(.top, Brand.PageHeader.top)
            .padding(.bottom, Brand.Window.pageMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .flavorTitle(Page.privacy.title)
    }

    private var deleteButton: some View {
        Button("Delete All...", systemImage: Brand.Symbol.delete) {
            confirmingDeleteAll = true
        }
        .buttonStyle(.awaazDestructive)
        .disabled(!appState.history.hasTakes)
        .accessibilityIdentifier("privacy.deleteAll")
        .awaazConfirmation(Self.deleteAllConfirmation, isPresented: $confirmingDeleteAll) {
            appState.history.deleteAll()
        }
    }

    /// What Delete All... asks first.
    static let deleteAllConfirmation = AwaazConfirmation(
        title: "Delete every take?",
        message: "Their text and audio are removed. This cannot be undone.",
        confirmTitle: "Delete All", identifier: "privacy.deleteAll.sheet")

    /// The store directory with the home folder as a tilde.
    private var storePath: String {
        (appState.storeDirectory.path(percentEncoded: false) as NSString)
            .abbreviatingWithTildeInPath
    }

    /// Where the key is, once the store says which custody opened it.
    private var encryption: String {
        let place =
            switch appState.custody {
            case .enclave?: "the Secure Enclave"
            case .keychain?: "the keychain"
            case .ephemeral?: "a throwaway file (an end-to-end test run)"
            case nil: "the Secure Enclave or the keychain"
            }
        return "Every take, its audio and your fixes, with a key in \(place)."
    }

    /// How long takes stay, as Keep takes for in Settings has it.
    private var kept: String {
        "\(appState.settings.keepTakes.summary) Change it in Settings, History."
    }

    /// A fact: the success check, then the row.
    private func fact(
        _ title: String, detail: Text, @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        SettingRow(title, detail: detail, selectableDetail: true) {
            Image(systemName: Brand.Symbol.granted)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Brand.Color.onAccent, Brand.Color.success)
                .font(.system(size: Brand.Window.factSymbolSize))
                .frame(width: Brand.Window.factSymbolColumn)
                .accessibilityHidden(true)
        } trailing: {
            trailing()
        }
    }

    private func exportAll() {
        guard let folder = ExportPanel.chooseFolder() else { return }
        appState.history.exportAll(to: folder)
    }

    /// The screen fact, with a note while a capture flag or the menu's Show Pill in Screenshots
    /// lets recordings see the live preview.
    private static func screenDetail(pillCapturable: Bool) -> String {
        let detail = "Nothing is captured until you hold the screen key. Not built yet."
        guard PreviewPanel.capturableForRecording || pillCapturable else { return detail }
        return detail
            + " Show Pill in Screenshots is on, so screenshots and recordings can see the live preview until you turn it off."
    }

    /// What learning from fixes reads and keeps, in the first notice's words.
    private static let fixesDetail =
        "After a paste, awaaz reads that text in that field until you send it. Only the swapped words, the app and the take are kept, encrypted with the rest. Off in Settings."
    private static let exportDetail =
        "A folder of text files and audio, plus your dictionary and the fixes it learned from."
    private static let deleteDetail = "Every take and its audio. Cannot be undone."
}
