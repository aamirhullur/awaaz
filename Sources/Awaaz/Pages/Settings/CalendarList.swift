import SwiftUI

// ADR 0017 D60
struct CalendarList: View {
    let accounts: [CalendarAccount]
    let arrived: Set<String>
    let counts: [String: Int]
    let off: Set<String>
    let turn: (String, _ on: Bool) -> Void
    // ADR 0017 D64
    var announce: @MainActor (String) -> Void = SavedCards.post
    @State var query: String
    @State private var scrollRequest: String?
    // ADR 0017 D64
    @State private var faded: Set<String> = []

    var body: some View {
        let _ = BenchCount.hit("CalendarList")
        let total = Self.total(accounts)
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if total > Brand.CalendarCard.searchedRows {
                    PageSearchField(
                        query: $query, width: nil, prompt: "Search calendars",
                        help: "Search calendars", identifier: "settings.calendar.search"
                    )
                    .padding(.horizontal, Brand.Card.rowPadding)
                    .padding(.vertical, Brand.Card.rowVerticalPadding)
                }
                // ADR 0017 D62
                if total > Brand.CalendarCard.shownRows {
                    ScrollView { rows }
                        .frame(height: Brand.CalendarCard.shownHeight)
                } else {
                    rows
                }
            }
            // ADR 0017 D64
            .onChange(of: arrived, initial: true) { old, new in
                faded.formIntersection(new)
                welcome(old == new ? new : new.subtracting(old))
            }
            .onChange(of: scrollRequest) { _, request in
                guard let request else { return }
                proxy.scrollTo(request, anchor: .top)
                scrollRequest = nil
            }
        }
    }

    // ADR 0017 D64
    private func welcome(_ ids: Set<String>) {
        let new = accounts.filter { ids.contains($0.id) }
        guard let first = new.first else { return }
        query = ""
        scrollRequest = first.id
        announce(Self.arrival(of: new))
    }

    static func arrival(of accounts: [CalendarAccount]) -> String {
        let names = accounts.map(\.name).formatted(.list(type: .and))
        let count = total(accounts)
        return "\(names) added, \(count == 1 ? "1 calendar" : "\(count) calendars")"
    }

    private static func total(_ accounts: [CalendarAccount]) -> Int {
        accounts.reduce(0) { $0 + $1.calendars.count }
    }

    static func matching(_ query: String, in accounts: [CalendarAccount]) -> [CalendarAccount] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard total(accounts) > Brand.CalendarCard.searchedRows, !query.isEmpty else {
            return accounts
        }
        return accounts.compactMap { account in
            if account.name.localizedStandardContains(query) { return account }
            let found = account.calendars.filter { $0.name.localizedStandardContains(query) }
            guard !found.isEmpty else { return nil }
            return CalendarAccount(
                id: account.id, name: account.name, kind: account.kind, calendars: found)
        }
    }

    @ViewBuilder private var rows: some View {
        let shown = Self.matching(query, in: accounts)
        VStack(spacing: 0) {
            ForEach(shown) { account in
                section(
                    account, isNew: arrived.contains(account.id) && !faded.contains(account.id))
            }
            if shown.isEmpty {
                Text("No calendar matches")
                    .font(Brand.Font.settingsBody)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .frame(height: Brand.CalendarCard.rowHeight)
            }
        }
    }

    private func section(_ account: CalendarAccount, isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(account.name)
                .font(Brand.CalendarCard.account)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, Brand.CalendarCard.accountTop)
                .padding(.bottom, Brand.Spacing.xxs)
                .padding(.horizontal, Brand.Card.rowPadding)
                .accessibilityAddTraits(.isHeader)
                .modifier(ArrivingRow(index: isNew ? 0 : nil))
            ForEach(Array(account.calendars.enumerated()), id: \.element.id) { index, calendar in
                CalendarSwitchRow(
                    calendar: calendar, account: account.name, count: counts[calendar.id],
                    isOn: Binding(
                        get: { !off.contains(calendar.id) }, set: { turn(calendar.id, $0) })
                )
                .modifier(ArrivingRow(index: isNew ? index + 1 : nil))
            }
        }
        .modifier(ArrivalWash(isNew: isNew, faded: { faded.insert(account.id) }))
    }
}

private struct CalendarSwitchRow: View {
    let calendar: CalendarAccount.Listed
    let account: String
    let count: Int?
    @Binding var isOn: Bool

    var body: some View {
        let _ = BenchCount.hit("CalendarSwitchRow")
        HStack(spacing: Brand.CalendarCard.squareGap) {
            CalendarSquare(color: calendar.color)
                .opacity(isOn ? 1 : Brand.CalendarCard.offSquare)
                .animation(Brand.CalendarCard.switched, value: isOn)
            Text(calendar.name)
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .opacity(isOn ? 1 : Brand.CalendarCard.offName)
                .animation(Brand.CalendarCard.switched, value: isOn)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(calendar.name)
            if let count {
                Text(NextCall.count(count))
                    .font(Brand.Card.note)
                    .monospacedDigit()
                    .foregroundStyle(Brand.Color.textTertiary)
                    .fixedSize()
            }
            Toggle("\(calendar.name), \(account)", isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .frame(height: Brand.CalendarCard.rowHeight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.calendar.\(calendar.id)")
    }
}

// ADR 0017 D64
private struct ArrivingRow: ViewModifier {
    let index: Int?
    @State private var hasArrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isIn = hasArrived || index == nil || reduceMotion
        content
            .opacity(isIn ? 1 : 0)
            .offset(y: isIn ? 0 : Brand.Arrival.rise)
            .onAppear {
                guard let index else { return }
                withAnimation(Brand.Arrival.row(index)) { hasArrived = true }
            }
    }
}

// ADR 0017 D64
private struct ArrivalWash: ViewModifier {
    let isNew: Bool
    let faded: () -> Void
    @State private var hasFaded = false
    @Environment(\.appearsActive) private var isActive

    func body(content: Content) -> some View {
        content
            .background(Brand.Color.arrival.opacity(isNew && !hasFaded ? 1 : 0))
            .onChange(of: isActive, initial: true) {
                guard isNew, isActive else { return }
                withAnimation(Brand.Arrival.washFade) {
                    hasFaded = true
                } completion: {
                    faded()
                }
            }
    }
}
