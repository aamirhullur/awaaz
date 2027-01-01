import AwaazCore
import AwaazSpeech
import SwiftUI

struct SettingsModelsSection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        AwaazCard(
            note: Text(
                appState.englishDownload.downloads
                    ? "English is heard by Parakeet Unified, downloaded once. Every other language is heard by Apple's recogniser."
                    : "English is heard by Parakeet Unified, bundled with the app. Every other language is heard by Apple's recogniser."
            )
        ) {
            if appState.englishDownload.downloads {
                SettingsEnglishModelRow()
                AwaazCardDivider()
            }
            SettingRow("Speech", detail: Text(speechDetail)) {
                HStack(spacing: Brand.Spacing.sm) {
                    speechStatus
                    Picker("Language", selection: localeIdentifier) {
                        ForEach(choices, id: \.identifier) { locale in
                            Text(name(of: locale)).tag(locale.identifier)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("settings.models.language")
                }
            }
            AwaazCardDivider()
            SettingToggle(
                "Hear long takes as you go",
                detail:
                    "English only. A long take is typed as fast as a short one when you finish.",
                isOn: $appState.settings.hearsLongTakesAsYouGo
            )
            .accessibilityIdentifier("settings.models.hearsLongTakesAsYouGo")
            AwaazCardDivider()
            SettingRow(
                "Writing",
                detail:
                    "Cleans up what you said before it is typed. Not chosen yet: the transcript goes in as heard."
            ) {
                Picker("Writing", selection: .constant(0)) {
                    Text("None").tag(0)
                }
                .labelsHidden()
                .fixedSize()
                .disabled(true)
                .accessibilityIdentifier("settings.models.writing")
            }
        }
        .onChange(of: appState.settings.locale) {
            Task { await appState.refreshPermissions() }
        }
    }

    private var localeIdentifier: Binding<String> {
        Binding(
            get: { (appState.settings.locale ?? .current).identifier },
            set: { appState.settings.locale = Locale(identifier: $0) })
    }

    private var installFailed: Bool {
        appState.permissions.speech == .notInstalled && appState.permissions.lastError != nil
    }

    private var speechDetail: String {
        installFailed
            ? "The download did not finish. Check your connection, then try again."
            : "Apple's on-device recogniser, downloaded once."
    }

    @ViewBuilder private var speechStatus: some View {
        switch appState.permissions.speech {
        case nil:
            ProgressView().controlSize(.small)
        case .installed?:
            SuccessLabel("Installed")
        case .downloading?:
            HStack(spacing: Brand.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Downloading").foregroundStyle(Brand.Color.textSecondary)
            }
        case .unsupported?:
            Text("Not supported").foregroundStyle(Brand.Color.textTertiary).fixedSize()
        case .notInstalled?:
            Button(installFailed ? "Retry" : "Install") {
                Task {
                    await appState.permissions.installSpeechAssets()
                    await appState.refreshPermissions()
                }
            }
            .buttonStyle(.awaazSmall)
            .fixedSize()
            .accessibilityIdentifier("settings.models.install")
        }
    }

    // ADR 0011 D220
    private var choices: [Locale] {
        let chosen = appState.settings.locale ?? .current
        let supported = appState.permissions.supportedLocales.sorted { name(of: $0) < name(of: $1) }
        if supported.contains(where: { $0.identifier == chosen.identifier }) {
            return supported
        }
        return [chosen] + supported
    }

    private func name(of locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }
}
