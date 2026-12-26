import AwaazStore
import SwiftUI

// ADR 0011 D368
struct MeetingsPage: View {
    @Bindable var model: MeetingsModel
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        let _ = BenchCount.hit("MeetingsPage")
        Group {
            if model.openID != nil {
                MeetingDetailView(
                    model: model,
                    openCalendar: offersCalendar ? { appState.openCalendarSettings() } : nil
                ) {
                    model.deleteOpen(undo: undoManager)
                } rename: { voice, name in
                    withAnimation(Brand.Motion.fade) {
                        model.rename(voice, to: name, undo: undoManager)
                    }
                } accept: { speaker in
                    withAnimation(Brand.Motion.fade) {
                        model.accept(speaker, undo: undoManager)
                    }
                }
            } else {
                MeetingsListView(model: model)
            }
        }
        .task { await model.follow(appState.meetings) }
    }

    // ADR 0017 D68
    private var offersCalendar: Bool {
        appState.calendarAccess == .undecided && model.conversation?.hasUnnamedVoice == true
    }
}

extension AppState {
    // ADR 0011 D369
    func openMeeting(_ id: UUID) {
        transcripts.open(id)
        openWindow(on: .meetings)
    }
}
