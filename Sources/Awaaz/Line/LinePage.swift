import SwiftUI

// ADR 0011 D403
struct LinePage<Head: View, Main: View, Side: View>: View {
    let line: LineModel
    var hasSide = true
    var isRead = true
    // ADR 0011 D371
    var newest: Int64?
    @ViewBuilder let head: Head
    @ViewBuilder let main: Main
    @ViewBuilder let side: Side
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isWide = true
    @State private var isAtEnd = true

    private static var end: String { "line.end" }

    private struct Settled: Equatable {
        let isRead: Bool
        let isWide: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    columns
                    Color.clear
                        .frame(height: 0)
                        .accessibilityHidden(true)
                        .id(Self.end)
                }
                .padding(.horizontal, Brand.Line.margin)
                .padding(.top, Brand.Line.headTop)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Bool.self) { geometry in
                    geometry.size.width >= Brand.Line.twoColumnLeast
                } action: { fits in
                    isWide = fits
                }
            }
            // ADR 0011 D404
            .contentMargins(.bottom, Brand.Line.pageBottom, for: .scrollContent)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height
                    >= geometry.contentSize.height - Brand.Meetings.followSlack
            } action: { _, isNow in
                isAtEnd = isNow
            }
            // ADR 0011 D404
            .onChange(of: Settled(isRead: isRead, isWide: isWide), initial: true) {
                arrive(proxy)
            }
            // ADR 0011 D404
            .task { arrive(proxy) }
            // ADR 0011 D371
            .onChange(of: newest) { _, newest in
                guard isAtEnd, newest != nil else { return }
                proxy.scrollTo(Self.end, anchor: .bottom)
            }
            .onChange(of: line.scroll) { _, scroll in
                guard let scroll else { return }
                // ADR 0011 D417
                withAnimation(reduceMotion || scroll.isAtOnce ? nil : Brand.Motion.fade) {
                    proxy.scrollTo(scroll.spot, anchor: scroll.isInSight ? nil : .center)
                }
            }
        }
    }

    // ADR 0011 D404
    private func arrive(_ proxy: ScrollViewProxy) {
        guard isRead else { return }
        if let spot = line.scroll?.spot, spot == line.lit {
            proxy.scrollTo(spot, anchor: .center)
        } else if newest != nil {
            proxy.scrollTo(Self.end, anchor: .bottom)
        }
    }

    @ViewBuilder private var columns: some View {
        if hasSide, isWide {
            HStack(alignment: .top, spacing: Brand.Line.columnGap) {
                column
                VStack(alignment: .leading, spacing: 0) { side }
                    .frame(width: Brand.Line.sideWidth, alignment: .leading)
                    // ADR 0011 D419
                    .visualEffect { side, geometry in
                        side.offset(
                            y: LineGeometry.sideDrop(
                                height: geometry.size.height,
                                in: geometry.bounds(of: .scrollView(axis: .vertical))))
                    }
            }
        } else {
            VStack(alignment: .leading, spacing: Brand.Spacing.xxl) {
                if hasSide { VStack(alignment: .leading, spacing: 0) { side } }
                column
            }
        }
    }

    private var column: some View {
        LazyVStack(alignment: .leading, spacing: 0) { main }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ADR 0011 D409
struct LineHead<Note: View, Actions: View>: View {
    let title: String
    var lead: String?
    @ViewBuilder let note: Note
    @ViewBuilder let actions: Actions

    var body: some View {
        TitleFirst(spacing: Brand.Spacing.lg, isAtTop: true) {
            VStack(alignment: .leading, spacing: Brand.Line.leadGap) {
                Text(title)
                    .font(Brand.PageHeader.title)
                    .tracking(Brand.PageHeader.titleTracking)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("line.title")
                if let lead {
                    Text(lead)
                        .font(Brand.Line.lead)
                        .monospacedDigit()
                        .foregroundStyle(Brand.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("line.lead")
                }
                note
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: Brand.PageHeader.actionsGap) { actions }
        }
        .padding(.bottom, Brand.PageHeader.bottom)
    }
}

extension LineHead where Note == EmptyView {
    init(title: String, lead: String?, @ViewBuilder actions: () -> Actions) {
        self.init(title: title, lead: lead, note: { EmptyView() }, actions: actions)
    }
}

// ADR 0011 D407
struct LinePromiseRow: View {
    let promise: LinePromise
    let line: LineModel
    var showsDay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDone = line.done.contains(promise.id)
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
            Button {
                withAnimation(reduceMotion ? nil : Brand.Motion.fade) {
                    line.setDone(promise, !isDone)
                }
            } label: {
                LineTick(isDone: isDone)
            }
            .buttonStyle(.plain)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - Brand.Line.tickDrop }
            .accessibilityLabel(promise.text)
            .accessibilityValue(isDone ? "Done" : "Not done")
            .accessibilityIdentifier("line.promise.tick")
            Button {
                line.open(promise.spot)
            } label: {
                VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                    Text(promise.text)
                        .font(Brand.Line.sideText)
                        .strikethrough(isDone)
                        .foregroundStyle(
                            isDone ? Brand.Color.textTertiary : Brand.Color.textPrimary)
                    Text("\(promise.place), \(time)")
                        .font(Brand.Journal.meta)
                        .foregroundStyle(Brand.Color.textTertiary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show where you said it")
            .accessibilityIdentifier("line.promise")
        }
        .onHover { line.hovered = $0 ? promise.spot : nil }
    }

    private var time: String {
        let time = promise.at.formatted(date: .omitted, time: .shortened)
        return showsDay
            ? "\(promise.at.formatted(.dateTime.weekday(.wide))) \(time)" : time
    }
}

private struct LineTick: View {
    let isDone: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    isDone ? Color.clear : Brand.Color.textTertiary,
                    lineWidth: Brand.Line.tickStroke
                )
                .background(isDone ? Brand.Color.listening : .clear, in: Circle())
            if isDone {
                Image(systemName: Brand.Symbol.ticked)
                    .font(Brand.Line.tickMark)
                    .foregroundStyle(Brand.Color.onAccent)
            }
        }
        .frame(width: Brand.Line.tick, height: Brand.Line.tick)
        .contentShape(Circle())
    }
}

struct LineSideHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Brand.Line.sideHeading)
            .foregroundStyle(Brand.Color.textPrimary)
            .padding(.bottom, Brand.Spacing.md)
            .accessibilityAddTraits(.isHeader)
    }
}
