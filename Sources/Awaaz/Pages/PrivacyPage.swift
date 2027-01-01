import AppKit
import AwaazCore
import SwiftUI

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
                            appState.englishDownload.downloads
                                ? "Only to download the English model, once. Nothing you say is ever sent."
                                : "None. The app has no network entitlement and makes no connections."
                        ))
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
                            .disabled(!canManageHistory)
                            .accessibilityIdentifier("privacy.exportAll")
                    }
                    AwaazCardDivider()
                    SettingRow(
                        "Delete everything",
                        detail: appState.deleteWaitsForTheCall
                            ? Self.deleteWaitsDetail : Self.deleteDetail
                    ) {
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

    // ADR 0011 D358
    private var deleteButton: some View {
        Button("Delete All...", systemImage: Brand.Symbol.delete) {
            confirmingDeleteAll = true
        }
        .buttonStyle(.awaazDestructive)
        .disabled(!canManageHistory || appState.deleteWaitsForTheCall)
        .accessibilityIdentifier("privacy.deleteAll")
        .awaazConfirmation(Self.deleteAllConfirmation, isPresented: $confirmingDeleteAll) {
            appState.deleteEverything()
        }
    }

    static let deleteAllConfirmation = AwaazConfirmation(
        title: "Delete all takes and meetings?",
        message: "Take text, audio and meeting transcripts will be removed. This cannot be undone.",
        confirmTitle: "Delete All", identifier: "privacy.deleteAll.sheet")

    private var storePath: String {
        (appState.storeDirectory.path(percentEncoded: false) as NSString)
            .abbreviatingWithTildeInPath
    }

    private var encryption: String {
        let place =
            switch appState.custody {
            case .enclave?: "the Secure Enclave"
            case .keychain?: "the keychain"
            case .ephemeral?: "a throwaway file (an end-to-end test run)"
            case nil: "the Secure Enclave or the keychain"
            }
        return "Your takes, audio, meetings and fixes, with a key in \(place)."
    }

    private var kept: String {
        "\(appState.settings.keepTakes.summary) Change it in Settings, History."
    }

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
        ExportPanel.exportAll(from: appState.history)
    }

    private var canManageHistory: Bool {
        appState.history.hasStoredHistory && !appState.history.isExportingAll
            && !appState.history.isDeletingAll
    }

    // ADR 0011 D217
    private static func screenDetail(pillCapturable: Bool) -> String {
        let detail = "Nothing is captured until you hold the screen key. Not built yet."
        guard PreviewPanel.capturableForRecording || pillCapturable else { return detail }
        return detail
            + " Show Pill in Screenshots is on, so screenshots and recordings can see the live preview until you turn it off."
    }

    // ADR 0009 D64
    private static let fixesDetail =
        "After a paste, awaaz reads that text in that field until you send it. Only the swapped words, the app and the take are kept, encrypted with the rest. Off in Settings."
    private static let exportDetail =
        "Your takes, audio, meeting transcripts, dictionary and fixes in a folder."
    private static let deleteDetail = "Every take, its audio and every meeting. Cannot be undone."
    static let deleteWaitsDetail =
        "Every take, its audio and every meeting. Available once the call stops."
}
