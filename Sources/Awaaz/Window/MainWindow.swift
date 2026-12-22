import SwiftUI

// ADR 0011 D319
struct MainWindow: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        Group {
            // ADR 0011 D411
            if appState.showsLine {
                LineWindow(line: appState.line)
            } else {
                pages
            }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(Brand.Color.background, for: .window)
        .frame(
            minWidth: Brand.Window.mainMinimumSize.width,
            minHeight: Brand.Window.mainMinimumSize.height
        )
        // ADR 0011 D322
        .onDisappear {
            undoManager?.removeAllActions(withTarget: appState.history)
            undoManager?.removeAllActions(withTarget: appState.transcripts)
            // ADR 0011 D416
            if appState.showsLine { appState.putLineAway() }
        }
    }

    private var pages: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: Brand.Sidebar.width)
            Divider()
                .ignoresSafeArea()
            // ADR 0011 D320
            detail
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .scrollContentBackground(.hidden)
                .background(Brand.Color.page.ignoresSafeArea())
        }
        // ADR 0011 D321
        .toolbar { ToolbarSpacer(.flexible) }
    }

    @ViewBuilder private var detail: some View {
        switch appState.page {
        case .today: TodayPage()
        case .takes: HistoryView(model: appState.history)
        case .meetings: MeetingsPage(model: appState.transcripts)
        case .dictionary: DictionaryPage()
        case .privacy: PrivacyPage()
        case .settings: SettingsPage()
        }
    }
}
