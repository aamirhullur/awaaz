import SwiftUI

/// The one window: the sidebar on the window's paper and the page in front a step lighter, a
/// hairline between them, with no inset card. A plain stack rather than a NavigationSplitView, whose sidebar is a
/// floating card that cannot be flattened; the sidebar's lists keep the arrow keys and
/// VoiceOver, and the window keeps its toolbar for the traffic lights; the search of Takes and
/// of the Dictionary sits in the page's header.
///
/// Every page opens with its own `PageHeader` and sets its `navigationTitle`, which titles the
/// window in the Window menu and Mission Control but is not drawn: the toolbar shows no title
/// and no background of its own, so the paper runs up under it.
struct MainWindow: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: Brand.Sidebar.width)
            Divider()
                .ignoresSafeArea()
            // A page wider than the window, the Apps page in a narrow one, is clipped rather than
            // pushing the sidebar out of the window.
            detail
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .scrollContentBackground(.hidden)
                .background(Brand.Color.page.ignoresSafeArea())
        }
        .toolbar(removing: .title)
        // Keeps the toolbar, and so every page's top, the same on every page; no page puts a
        // control in it.
        .toolbar { ToolbarSpacer(.flexible) }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(Brand.Color.background, for: .window)
        .frame(
            minWidth: Brand.Window.mainMinimumSize.width,
            minHeight: Brand.Window.mainMinimumSize.height
        )
        // Deleted takes can be put back until the window closes, whichever page is in front.
        .onDisappear {
            undoManager?.removeAllActions(withTarget: appState.history)
        }
    }

    @ViewBuilder private var detail: some View {
        switch appState.page {
        case .today: TodayPage()
        case .takes: HistoryView(model: appState.history)
        case .dictionary: DictionaryPage()
        case .apps: AppsPage()
        case .privacy: PrivacyPage()
        case .settings: SettingsPage()
        }
    }
}
