import AppKit
import AwaazCore
import AwaazStore
import SwiftUI

// ADR 0011 D298
struct TodayPage: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let openTake: ((HistoryRow.ID?) -> Void)?
    private let openDictionary: (() -> Void)?
    @State private var highlighted: HistoryRow.ID?
    @State private var isTwoColumns = true

    init(
        openTake: ((HistoryRow.ID?) -> Void)? = nil, openDictionary: (() -> Void)? = nil
    ) {
        self.openTake = openTake
        self.openDictionary = openDictionary
    }

    var body: some View {
        let _ = BenchCount.hit("TodayPage")
        // ADR 0011 D299
        TimelineView(.everyMinute) { timeline in
            let now = AppClock.now(or: timeline.date)
            content(
                TodaySummary(
                    rows: appState.history.rows, outcomes: appState.history.outcomes,
                    records: appState.vocabulary.records,
                    todayStats: appState.history.todayStats,
                    weekStats: appState.history.weekStats, now: now),
                now: now)
        }
        .flavorTitle("Today")
    }

    private func content(_ summary: TodaySummary, now: Date) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TodayHeadline(summary: summary)
                    TodayDayTrace(summary: summary, highlighted: highlighted) { id in
                        highlight(id, proxy: proxy)
                    }
                    .padding(Brand.Today.traceMargin)
                    columns(summary)
                }
                .padding(Brand.Today.pagePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Bool.self) { geometry in
                    geometry.size.width >= Brand.Today.twoColumnMinWidth
                } action: { fits in
                    isTwoColumns = fits
                }
            }
        }
    }

    @ViewBuilder private func columns(_ summary: TodaySummary) -> some View {
        if isTwoColumns {
            HStack(alignment: .top, spacing: Brand.Today.columnGap) {
                takes(summary)
                side(summary)
                    .frame(width: Brand.Today.sideColumnWidth)
            }
        } else {
            VStack(alignment: .leading, spacing: Brand.Spacing.xxl) {
                takes(summary)
                side(summary)
            }
        }
    }

    private func takes(_ summary: TodaySummary) -> some View {
        // ADR 0011 D300
        LazyVStack(alignment: .leading, spacing: 0) {
            TodaySectionLabel(title: "Takes", link: "All takes") { open(nil) }
            if summary.isEmpty {
                Text(
                    appState.settings.hotkey.emptyHistoryBody(
                        toggles: appState.settings.tapsToToggle)
                )
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textSecondary)
            }
            ForEach(summary.takes) { row in
                TodayTakeRow(
                    row: row, taughtAWord: summary.taughtAWord(row),
                    isHighlighted: row.id == highlighted,
                    select: { highlighted = row.id },
                    open: { open(row.id) },
                    pasteAgain: { appState.history.startPasteAgain(row.id) },
                    pasteAgainNote: appState.history.pasteAgainNote.flatMap {
                        $0.take == row.id ? $0.caption : nil
                    }
                )
                .id(row.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func side(_ summary: TodaySummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayLearnedList(words: summary.learned, openDictionary: showDictionary) { word in
                appState.vocabulary.removeLearned(spoken: word.heard)
            }
            if !summary.week.isEmpty {
                TodayWeekList(facts: summary.week)
                    .padding(.top, Brand.Today.weekTop)
            }
        }
    }

    private func highlight(_ id: HistoryRow.ID, proxy: ScrollViewProxy) {
        highlighted = highlighted == id ? nil : id
        guard let highlighted else { return }
        if reduceMotion {
            proxy.scrollTo(highlighted)
        } else {
            withAnimation(Brand.Motion.fade) { proxy.scrollTo(highlighted) }
        }
    }

    // ADR 0011 D301
    private func open(_ id: HistoryRow.ID?) {
        if let openTake {
            openTake(id)
            return
        }
        let history = appState.history
        if let id {
            history.query = ""
            history.filter = .all
            history.select(id, scroll: true)
        }
        appState.page = .takes
    }

    private func showDictionary() {
        if let openDictionary {
            openDictionary()
        } else {
            appState.page = .dictionary
        }
    }
}

#Preview("Today, sample day") {
    let now = Date.now
    let samples: [(minutesAgo: Int, seconds: Int, app: String, landed: Bool, text: String)] = [
        (8, 14, "Tern Pad", true, "Can you check why the pill jumps when I drag it near the Dock?"),
        (19, 11, "Cvix", true, "Run the eval again on the last fifty takes and compare."),
        (48, 6, "Tern Pad", false, "Also make sure the export deletes the decrypted audio."),
        (95, 48, "Tern Pad", true, "So here is the thing, I do like what they have."),
        (400, 9, "Arc", true, "Do we have any open items left?"),
    ]
    let rows = samples.map { sample in
        HistoryRow(
            TakeRecord(
                startedAt: now.addingTimeInterval(-Double(sample.minutesAgo) * 60),
                durationMs: sample.seconds * 1000, rawText: sample.text, finalText: sample.text,
                mode: .dictate, appName: sample.app,
                receipt: sample.landed ? Receipt(appName: sample.app, text: sample.text) : nil,
                levels: (0..<sample.seconds * 12).map { UInt8(($0 * 37) % 200 + 40) }))
    }
    let summary = TodaySummary(rows: rows, now: now)
    return VStack(alignment: .leading, spacing: 0) {
        TodayHeadline(summary: summary)
        TodayDayTrace(summary: summary, highlighted: rows[1].id) { _ in }
            .padding(Brand.Today.traceMargin)
        ForEach(summary.takes) { row in
            TodayTakeRow(
                row: row, taughtAWord: row.id == rows[1].id, isHighlighted: row.id == rows[1].id,
                select: {}, open: {})
        }
    }
    .padding(Brand.Today.pagePadding)
    .frame(width: 760)
    .background(Brand.Color.background)
}
