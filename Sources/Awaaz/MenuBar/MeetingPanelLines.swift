import AppKit
import SwiftUI

// ADR 0011 D384
struct MeetingPanelLines: View {
    let excerpt: MeetingExcerpt
    let isPaused: Bool
    // ADR 0011 D396
    var shorter: CGFloat = 0
    var names = ShortNames([])
    @State private var follow = LinesFollow()
    @State private var mover = LinesFollow.Mover.nobody
    @State private var lander = OverlayScroller.Lander()
    @State private var landing = false
    @State private var place = LinesFollow.Place()
    @State private var above: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.latestPresses) private var latestPresses

    var body: some View {
        let flagged = excerpt.flagged
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Brand.Meeting.rowGap) {
                ForEach(excerpt.rows) { row in
                    MeetingPanelRow(
                        row: row, isFlagged: flagged.contains(row.id), isPaused: isPaused,
                        names: names
                    )
                    .transition(arrival)
                }
            }
            .padding(.top, Brand.Meeting.sectionGap)
            .padding(.bottom, Brand.Meeting.rowGap)
            .animation(reduceMotion ? nil : Brand.Meeting.rowMove, value: excerpt.rows.count)
            .background { OverlayScroller(marked: marked, lander: lander) }
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .scrollIndicatorsFlash(onAppear: true)
        .onScrollPhaseChange { _, phase, context in
            mover = LinesFollow.Mover(phase)
            let here = LinesFollow.Place(context.geometry)
            switch mover {
            case .person:
                scroll(follow.marked(.phase, at: here))
            case .nobody where phase == .idle:
                scroll(follow.settled(at: here))
            default:
                break
            }
        }
        .onScrollGeometryChange(for: LinesFollow.Place.self, of: LinesFollow.Place.init) {
            old, new in
            place = new
            let assistive = Self.assistive
            if follow.assisted != assistive { follow.assisted = assistive }
            let request = follow.moved(from: old, to: new, by: mover)
            if landing, new.offset != old.offset {
                landing = false
                scroll(follow.settled(at: new))
            } else {
                scroll(request)
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) {
            min(max($0.contentOffset.y, 0), Brand.Meeting.edgeFade)
        } action: { _, depth in
            above = depth
        }
        // ADR 0011 D384
        .onChange(of: latestPresses) { jumpToLatest() }
        .accessibilityIdentifier("meeting.lines")
        .frame(
            height: Brand.Meeting.linesHeight + Brand.Meeting.sectionGap
                + Brand.Meeting.linesEnd - shorter
        )
        .mask { edges }
        .overlay {
            if excerpt.rows.isEmpty {
                Text("Lines show here as they are heard.")
                    .font(Brand.Meeting.line)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
        }
        .overlay(alignment: .bottom) {
            if showsLatest {
                latest.transition(latestTransition)
            }
        }
    }

    private var showsLatest: Bool { follow.showsLatest(at: place) }

    private var arrival: AnyTransition {
        reduceMotion
            ? .opacity.animation(Brand.Meeting.rowMove)
            : .opacity.combined(with: .offset(y: Brand.Meeting.rowRise))
                .animation(Brand.Meeting.rowMove)
    }

    // ADR 0011 D384
    private var edges: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                fade(from: .top).overlay {
                    Color.black.opacity(1 - above / Brand.Meeting.edgeFade)
                }
                Color.black
                fade(from: .bottom).overlay {
                    Color.black.opacity(showsLatest ? 0 : 1)
                }
            }
            RadialGradient(
                colors: [.black, .clear], center: .center, startRadius: Self.latestReach,
                endRadius: Self.latestReach + Brand.Meeting.latestClear
            )
            .frame(
                width: (Self.latestReach + Brand.Meeting.latestClear) * 2,
                height: (Self.latestReach + Brand.Meeting.latestClear) * 2
            )
            .padding(.bottom, Brand.Meeting.latestInset - Brand.Meeting.latestClear)
            .blendMode(.destinationOut)
            .opacity(showsLatest ? 1 : 0)
        }
        .compositingGroup()
        .animation(reduceMotion ? nil : Brand.Meeting.rowMove, value: showsLatest)
    }

    private static let latestReach = Brand.Meeting.latestSize / 2

    private func fade(from edge: UnitPoint) -> some View {
        LinearGradient(
            stops: Brand.Meeting.fadeRamp.map {
                .init(color: .black.opacity($0.ink), location: $0.at)
            },
            startPoint: edge, endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Brand.Meeting.edgeFade)
    }

    private var latest: some View {
        Button(action: jumpToLatest) {
            Image(systemName: Brand.Symbol.meetingLatest)
                .font(Brand.Meeting.latestGlyph)
                .foregroundStyle(Brand.Color.textPrimary)
                .frame(width: Brand.Meeting.latestSize, height: Brand.Meeting.latestSize)
                .background(Brand.Color.floating, in: .circle)
                .overlay { Circle().strokeBorder(Brand.Color.floatingEdge, lineWidth: 0.5) }
                .shadow(
                    color: .black.opacity(Brand.Meeting.latestShadowOpacity),
                    radius: Brand.Meeting.latestShadowRadius, y: 1
                )
                .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .help("Jump to the latest line")
        .accessibilityLabel("Jump to Latest")
        .accessibilityIdentifier("meeting.latest")
        .padding(.bottom, Brand.Meeting.latestInset)
    }

    private var latestTransition: AnyTransition {
        .asymmetric(
            insertion: reduceMotion
                ? .opacity.animation(Brand.Meeting.rowMove)
                : .opacity.animation(Brand.Meeting.latestFade)
                    .combined(
                        with: .scale(scale: 0.9, anchor: .bottom)
                            .combined(with: .offset(y: Brand.Meeting.rowRise))
                            .animation(Brand.Meeting.rowMove)),
            removal: .opacity.animation(.easeOut(duration: Brand.Meeting.fadeOutSeconds)))
    }

    private func jumpToLatest() {
        scroll(follow.jump(at: place))
    }

    // ADR 0011 D384
    private func marked(_ mark: OverlayScroller.Mark) {
        var here = place
        here.offset = mark.offset
        switch mark.kind {
        case .liveStarted:
            scroll(follow.marked(.live, at: here))
        case .liveEnded:
            scroll(follow.liveEnded(at: here))
        case .wheelBegan:
            follow.began()
        case .wheel(let way):
            follow.went(way)
        case .scroller(let way):
            follow.went(way)
            scroll(follow.marked(.scroller, at: here))
        }
    }

    // ADR 0011 D384
    private static var assistive: Bool {
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled
    }

    // ADR 0011 D384
    private func scroll(_ request: LinesFollow.Scroll) {
        switch request {
        case .stay:
            if !follow.isFollowing { lander.hold() }
        case .hold:
            lander.hold()
        case .bottom:
            landing = reduceMotion
            lander.land(over: reduceMotion ? 0 : Brand.Meeting.rowSeconds)
        case .end:
            landing = reduceMotion
            lander.land(over: reduceMotion ? 0 : Brand.Meeting.jumpSeconds)
        }
    }

    private struct PressStyle: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
        }
    }
}

extension EnvironmentValues {
    // ADR 0011 D384
    @Entry var latestPresses = 0
}
