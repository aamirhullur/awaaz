import SwiftUI

// ADR 0011 D404
nonisolated struct LineZooming<Drawn: View>: ViewModifier, Animatable {
    var zoom: LineZoom
    let drawn: @MainActor (LineZoom) -> Drawn

    var animatableData: LineZoom.AnimatableData {
        get { zoom.animatableData }
        set { zoom.animatableData = newValue }
    }

    @MainActor func body(content: Content) -> some View {
        content.overlay { drawn(zoom) }
    }
}

// ADR 0011 D403
struct LineStrip: View {
    let line: LineModel
    let scene: LineScene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoom: LineZoom
    @State private var height: CGFloat
    @State private var width: CGFloat = 0
    @State private var pointer: CGPoint?

    init(line: LineModel, scene: LineScene) {
        self.line = line
        self.scene = scene
        _zoom = State(initialValue: line.zoom)
        _height = State(initialValue: line.height)
    }

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .modifier(LineZooming(zoom: zoom) { zoom in drawing(zoom) })
            .clipped()
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            .onContinuousHover(coordinateSpace: .local) { phase in hover(phase) }
            .onTapGesture(coordinateSpace: .local) { point in tap(point) }
            .overlay(alignment: .topLeading) { tip }
            .onChange(of: line.zoom) { _, next in move(to: next) }
            .onChange(of: line.height) { _, next in
                withAnimation(motion) { height = next }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("line.strip")
    }

    private var motion: Animation? { reduceMotion ? nil : Brand.Line.zoom }

    @ViewBuilder private func drawing(_ zoom: LineZoom) -> some View {
        Canvas { context, size in
            LinePainter(
                scene: scene, geometry: scene.geometry(width: size.width, zoom: zoom),
                height: size.height
            )
            .paint(&context)
        }
        // ADR 0011 D412
        .accessibilityChildren { spoken }
        .overlay(alignment: .topLeading) {
            if let call = scene.focus, zoom.call > Brand.Line.lanesFrom {
                LineLanes(line: line, call: call)
                    .opacity(
                        LineGeometry.unit(
                            (zoom.call - Brand.Line.lanesFrom) / (1 - Brand.Line.lanesFrom)))
            }
        }
    }

    // ADR 0011 D404
    private func move(to next: LineZoom) {
        if zoom.week > 0.5, next.week < 0.5 {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { zoom.row = next.row }
        }
        withAnimation(motion) { zoom = next }
    }

    private var resting: LineGeometry { scene.geometry(width: width, zoom: line.zoom) }

    private func hover(_ phase: HoverPhase) {
        switch phase {
        case .active(let point):
            pointer = point
            let spot = scene.spot(at: point, in: resting)
            if line.hovered != spot { line.hovered = spot }
        case .ended:
            pointer = nil
            line.hovered = nil
        }
    }

    private func tap(_ point: CGPoint) {
        if let spot = scene.spot(at: point, in: resting) {
            if line.zoom.week == 0, case .talk = spot { return line.show(spot) }
            if line.zoom.call == 1 { return line.show(spot) }
            return line.open(spot)
        }
        guard line.zoom.week == 1 else { return }
        let day = scene.days[scene.row(at: point.y, in: resting)].day
        if day <= line.today { line.go(to: .day, day: day) }
    }

    @ViewBuilder private var tip: some View {
        if let pointer, let spot = scene.hovered, let tip = scene.tip(for: spot) {
            let row = scene.row(at: pointer.y, in: resting)
            let under = line.zoom.week == 1 ? resting.rowTop(row) + resting.rowHeight : height
            LineTipPlace(at: CGPoint(x: pointer.x, y: under + Brand.Line.tipGap)) {
                LineTipView(tip: tip)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // ADR 0011 D412
    @ViewBuilder private var spoken: some View {
        let days = line.zoom.week == 1 ? scene.days : scene.days.filter { $0.day == line.shownDay }
        ForEach(days) { day in
            if line.zoom.week == 1, day.day <= line.today {
                Button(day.day.formatted(.dateTime.weekday(.wide).month(.wide).day())) {
                    line.go(to: .day, day: day.day)
                }
            }
            ForEach(day.calls) { call in
                Button("\(call.title), \(MeetingListRow.durationLabel(call.length))") {
                    line.open(.call(call.id))
                }
            }
            ForEach(day.events.filter { $0.end > scene.now }) { event in
                Text(
                    "\(event.title), \(event.start.formatted(date: .omitted, time: .shortened)), from your calendar"
                )
            }
        }
    }
}

// ADR 0011 D403
struct LineTipPlace: Layout {
    let at: CGPoint

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard let tip = subviews.first else { return }
        let size = tip.sizeThatFits(ProposedViewSize(width: Brand.Line.tipWidth, height: nil))
        let edge = Brand.Line.tipEdge
        let x = min(max(at.x - size.width / 2, edge), max(bounds.width - size.width - edge, edge))
        tip.place(
            at: CGPoint(x: bounds.minX + x, y: bounds.minY + at.y),
            proposal: ProposedViewSize(size))
    }
}

struct LineTipView: View {
    let tip: LineScene.Tip

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Line.tipRadius, style: .continuous)
        VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
            Text(tip.about)
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
            Text(tip.text)
                .font(Brand.Line.tipText)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(Brand.Line.tipLines)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Brand.Spacing.md)
        .padding(.vertical, Brand.Spacing.sm)
        .background(Brand.Color.surfaceElevated, in: shape)
        .overlay { shape.strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth) }
        .shadow(
            color: .black.opacity(Brand.Line.askShadowOpacity), radius: Brand.Line.askShadowRadius,
            y: Brand.Line.askShadowOffset)
    }
}
