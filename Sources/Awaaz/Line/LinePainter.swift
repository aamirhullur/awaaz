import SwiftUI

// ADR 0011 D403
struct LinePainter {
    let scene: LineScene
    let geometry: LineGeometry
    let height: CGFloat

    private var zoom: LineZoom { geometry.zoom }

    func paint(_ context: inout GraphicsContext) {
        hours(context)
        for index in scene.days.indices {
            let top = geometry.rowTop(index)
            guard top < height, top + geometry.rowHeight > 0 else { continue }
            row(index, context)
        }
        for hit in scene.hits { mark(hit, context) }
    }

    private func hours(_ context: GraphicsContext) {
        var context = context
        let y = height - Brand.Line.hoursBottom
        let shown = geometry.shown
        let points =
            (geometry.right - geometry.left) / CGFloat(shown.upperBound - shown.lowerBound)
        context.opacity = LineGeometry.unit(1 - zoom.call * 2.4)
        if context.opacity > 0 {
            let step = [1, 2, 3, 4, 6].first { points * CGFloat($0) >= Brand.Line.hourLabelLeast }
            let first = Int(shown.lowerBound.rounded(.up))
            let last = Int(shown.upperBound.rounded(.down))
            if last >= first {
                for hour in stride(from: first, through: last, by: step ?? 6) {
                    label(Self.name(ofHour: hour), at: geometry.x(Double(hour)), y: y, context)
                }
            }
        }
        guard let focus = scene.focus, let start = geometry.callHours?.lowerBound else { return }
        context.opacity = LineGeometry.unit((zoom.call - 0.55) * 2.6)
        guard context.opacity > 0 else { return }
        let minutes = focus.length / 60
        let step = [1, 2, 5, 10, 15, 30, 60].first { minutes / Double($0) <= 10 } ?? 120
        for minute in stride(from: 0, through: Int(minutes), by: step) {
            label(
                MeetingConversation.clock(Double(minute) * 60),
                at: geometry.x(start + Double(minute) / 60), y: y, context)
        }
    }

    private func label(_ text: String, at x: CGFloat, y: CGFloat, _ context: GraphicsContext) {
        guard x > 0, x < geometry.width else { return }
        context.draw(
            Text(text).font(Brand.Line.hours).foregroundStyle(Brand.Color.textTertiary),
            at: CGPoint(x: x, y: y), anchor: .center)
    }

    static func name(ofHour hour: Int) -> String {
        let calendar = AppClock.calendar
        let day = calendar.startOfDay(for: AppClock.now)
        let date = calendar.date(bySettingHour: hour % 24, minute: 0, second: 0, of: day) ?? day
        return date.formatted(.dateTime.hour())
    }

    private func row(_ index: Int, _ context: GraphicsContext) {
        let day = scene.days[index]
        let here = index == scene.shown
        let week = zoom.week
        let base = geometry.base(index)
        let sliding = abs(zoom.row - Double(scene.shown)) > 0.01
        let away = here ? 1 : max(LineGeometry.unit(week * 1.6 - 0.2), sliding ? 1 - week : 0)
        let fade =
            away * (here ? 1 : (1 - zoom.call) * geometry.room(forRow: index, height: height))
            * LineGeometry.between(1, Brand.Line.dimmed, zoom.dim)
        guard fade > 0.01 else { return }
        let quiet = fade * LineGeometry.unit(1 - zoom.call * 1.8)
        name(day, here: here, base: base, opacity: week * fade, context)

        let now = day.hour(scene.now)
        let isToday = now >= 0 && now < 24
        let caret = isToday ? geometry.x(now) : nil
        let talks = stretches(of: day, before: caret)
        still(day, talks: talks, caret: caret, now: now, base: base, opacity: quiet, context)
        for talk in talks { draw(talk, base: base, opacity: quiet, context) }
        for call in day.calls {
            draw(call, on: day, base: base, fade: fade, quiet: quiet, context)
        }
        for event in day.events where event.end > scene.now {
            draw(event, on: day, base: base, opacity: quiet, context)
        }
        if let caret { draw(caret: caret, base: base, opacity: quiet, context) }
    }

    private func name(
        _ day: LineDay, here: Bool, base: CGFloat, opacity: Double, _ context: GraphicsContext
    ) {
        guard opacity > 0.02 else { return }
        var context = context
        context.opacity = opacity
        // ADR 0011 D417
        if here, scene.isPicking {
            let ground = CGRect(
                x: Brand.Line.margin - Brand.Spacing.sm, y: base - Brand.Line.laneLabelHeight / 2,
                width: Brand.Line.weekGutter - Brand.Spacing.sm, height: Brand.Line.laneLabelHeight)
            context.fill(
                Path(roundedRect: ground, cornerRadius: Brand.Line.crumbRadius),
                with: .color(Brand.Color.picked))
        }
        let isToday = AppClock.calendar.isDate(day.day, inSameDayAs: scene.now)
        context.draw(
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(Brand.Line.dayName.weight(isToday ? .semibold : .regular))
                .foregroundStyle(here ? Brand.Color.textPrimary : Brand.Color.textSecondary),
            at: CGPoint(x: Brand.Line.margin, y: base), anchor: .leading)
        context.draw(
            Text(day.day.formatted(.dateTime.day())).font(Brand.Line.dayNumber)
                .foregroundStyle(Brand.Color.textTertiary),
            at: CGPoint(x: Brand.Line.margin + Brand.Line.weekGutter / 2, y: base),
            anchor: .leading)
    }

    // ADR 0011 D403
    private struct Stretch {
        var start: CGFloat
        var end: CGFloat
        var rows: [(row: HistoryRow, start: CGFloat, end: CGFloat)]
    }

    private func stretches(of day: LineDay, before caret: CGFloat?) -> [Stretch] {
        var stretches: [Stretch] = []
        for row in day.talks.sorted(by: { $0.startedAt < $1.startedAt }) {
            let half = geometry.talkHalf(seconds: row.duration.seconds)
            var center = geometry.x(day.hour(row.startedAt))
            if let caret { center = min(center, caret - Brand.Line.caretGap - half) }
            let part = (row: row, start: center - half, end: center + half)
            if let last = stretches.last, part.start < last.end + Brand.Line.touchGap {
                stretches[stretches.count - 1].end = max(last.end, part.end)
                stretches[stretches.count - 1].rows.append(part)
            } else {
                stretches.append(Stretch(start: part.start, end: part.end, rows: [part]))
            }
        }
        return stretches
    }

    private func still(
        _ day: LineDay, talks: [Stretch], caret: CGFloat?, now: Double, base: CGFloat,
        opacity: Double, _ context: GraphicsContext
    ) {
        guard now >= 0, opacity > 0 else { return }
        let calls = day.calls.map {
            (
                geometry.x(day.hour($0.start)) - Brand.Line.callInset,
                geometry.x(day.hour($0.end)) + Brand.Line.callInset
            )
        }
        let spoken = (talks.map { ($0.start, $0.end) } + calls).sorted { $0.0 < $1.0 }
        let end = caret.map { $0 - Brand.Line.caretGap } ?? geometry.right
        var from = geometry.left
        var path = Path()
        for (start, stop) in spoken {
            if start - Brand.Line.quietGap > from {
                path.move(to: CGPoint(x: from, y: base))
                path.addLine(to: CGPoint(x: min(start - Brand.Line.quietGap, end), y: base))
            }
            from = max(from, stop + Brand.Line.quietGap)
        }
        if end > from {
            path.move(to: CGPoint(x: from, y: base))
            path.addLine(to: CGPoint(x: end, y: base))
        }
        var context = context
        context.opacity = opacity
        context.stroke(
            path, with: .color(Brand.Color.separator), style: stroke(Brand.Line.quietStroke))
    }

    private func draw(
        _ stretch: Stretch, base: CGFloat, opacity: Double, _ context: GraphicsContext
    ) {
        guard opacity > 0, stretch.end > 0, stretch.start < geometry.width else { return }
        var context = context
        context.opacity = opacity
        let marked = stretch.rows.contains { scene.isMarked(.talk($0.row.id)) }
        let missed = stretch.rows.allSatisfy(\.row.didNotLand)
        let height = LineGeometry.between(Brand.Line.dayWave, Brand.Line.weekWave, zoom.week)
        let path = LineWave.path(
            from: stretch.start, to: stretch.end, base: base,
            height: height * (marked ? Brand.Line.litGrowth : 1),
            seed: Double(stretch.rows[0].row.durationSeed),
            tightness: LineGeometry.between(1, 1.25, zoom.week)
        ) { x in
            guard let part = stretch.rows.last(where: { $0.start <= x }) ?? stretch.rows.first
            else { return 0 }
            return LineWave.loudness(
                part.row.levels, at: Double((x - part.start) / max(part.end - part.start, 1)))
        }
        context.stroke(
            path,
            with: .color(
                missed
                    ? Brand.Color.textTertiary
                    : marked ? Brand.Color.accent : Brand.Color.listening),
            style: stroke(marked ? Brand.Line.litStroke : Brand.Line.stroke))
        guard zoom.week < 0.6 else { return }
        for part in stretch.rows where part.row.didNotLand {
            context.opacity = opacity * (1 - zoom.week)
            dot(
                CGPoint(x: (part.start + part.end) / 2, y: base - Brand.Line.missedDotRise),
                size: Brand.Line.missedDot, color: Brand.Color.missed, context)
        }
    }

    private func draw(
        _ call: LineCall, on day: LineDay, base: CGFloat, fade: Double, quiet: Double,
        _ context: GraphicsContext
    ) {
        let isFocus = call.id == scene.focus?.id
        let near = isFocus ? zoom.call : 0
        let opacity = isFocus ? fade : quiet
        guard opacity > 0.01 else { return }
        let week = zoom.week
        let start = geometry.x(day.hour(call.start))
        let end = geometry.x(day.hour(call.end))
        let marked = scene.isMarked(.call(call.id))
        let edges = geometry.callEdges(base: base, people: call.people.count, near: near)
        let box = CGRect(
            x: start - Brand.Line.callInset, y: edges.lowerBound,
            width: end - start + Brand.Line.callInset * 2,
            height: edges.upperBound - edges.lowerBound)
        var context = context
        context.opacity = opacity * LineGeometry.unit((1 - near) * 4)
        if context.opacity > 0 {
            let shape = Path(
                roundedRect: box, cornerRadius: Brand.Line.callRadius, style: .continuous)
            context.fill(shape, with: .color(Brand.Color.surfaceElevated))
            context.stroke(
                shape, with: .color(marked ? Brand.Color.textTertiary : Brand.Color.separator),
                lineWidth: Brand.Panel.edgeWidth)
        }
        if week < 0.6 {
            context.opacity =
                opacity * LineGeometry.unit(1 - week * 2) * LineGeometry.unit(1 - near * 3)
            title(call.title, over: box, until: room(after: call, on: day), marked, context)
        }
        lanes(of: call, on: day, base: base, near: near, opacity: opacity, end: end, context)
    }

    private func room(after call: LineCall, on day: LineDay) -> CGFloat {
        let next = (day.calls.map(\.start) + day.events.map(\.start)).filter { $0 > call.start }
        return next.min().map { geometry.x(day.hour($0)) - Brand.Line.titleGap }
            ?? geometry.right
    }

    private func title(
        _ text: String, over box: CGRect, until limit: CGFloat, _ marked: Bool,
        _ context: GraphicsContext
    ) {
        guard context.opacity > 0 else { return }
        let width = min(
            max(limit - box.minX, Brand.Line.titleLeast), box.width + Brand.Line.titleRoom)
        let drawn = context.resolve(
            Text(Self.fitted(text, to: width, context)).font(Brand.Line.title)
                .foregroundStyle(marked ? Brand.Color.textPrimary : Brand.Color.textSecondary))
        context.draw(
            drawn, at: CGPoint(x: box.minX + 1, y: box.minY - Brand.Line.titleGap),
            anchor: .bottomLeading)
    }

    private static func fitted(
        _ text: String, to width: CGFloat, _ context: GraphicsContext
    ) -> String {
        func size(_ text: String) -> CGFloat {
            context.resolve(Text(text).font(Brand.Line.title))
                .measure(in: CGSize(width: CGFloat.infinity, height: .infinity)).width
        }
        guard size(text) > width else { return text }
        var kept = text
        while kept.count > 1, size(kept + "...") > width { kept.removeLast() }
        return kept.trimmingCharacters(in: .whitespaces) + "..."
    }

    private func lanes(
        of call: LineCall, on day: LineDay, base: CGFloat, near: Double, opacity: Double,
        end: CGFloat, _ context: GraphicsContext
    ) {
        let split = LineGeometry.unit((near - 0.12) * 4)
        var context = context
        if near > 0.5 {
            context.opacity = opacity * LineGeometry.unit((near - 0.5) * 2)
            for person in call.people.indices.prefix(Brand.Line.mostLanes) {
                let y = laneY(person, near: near, base: base)
                var path = Path()
                path.move(
                    to: CGPoint(
                        x: max(geometry.x(day.hour(call.start)), geometry.left), y: y))
                path.addLine(to: CGPoint(x: end, y: y))
                context.stroke(
                    path, with: .color(Brand.Color.separator), lineWidth: Brand.Panel.edgeWidth)
            }
        }
        context.opacity = opacity
        voice(
            of: call, on: day, near: near, end: end, y: laneY(0, near: near, base: base), context
        ) { $0 == 0 }
        if split < 1 {
            context.opacity = opacity * (1 - split)
            voice(
                of: call, on: day, near: near, end: end, y: laneY(1, near: near, base: base),
                context
            ) { $0 > 0 }
        }
        guard split > 0, call.people.count > 1 else { return }
        context.opacity = opacity * split
        let last = min(call.people.count, Brand.Line.mostLanes) - 1
        for person in 1...last {
            voice(
                of: call, on: day, near: near, end: end,
                y: laneY(person, near: near, base: base), context
            ) { person == last ? $0 >= last : $0 == person }
        }
    }

    private func laneY(_ person: Int, near: Double, base: CGFloat) -> CGFloat {
        near > 0
            ? geometry.laneY(person, base: base)
            : base + LineGeometry.between(
                Brand.Line.callHeight, Brand.Line.weekCallHeight, zoom.week)
                * Brand.Line.callLane * (person == 0 ? -1 : 1)
    }

    private func voice(
        of call: LineCall, on day: LineDay, near: Double, end: CGFloat, y: CGFloat,
        _ context: GraphicsContext, whose: (Int) -> Bool
    ) {
        let start = day.hour(call.start)
        let least = LineGeometry.between(CGFloat(9), 11, near)
        var runs: [(start: CGFloat, end: CGFloat, seed: Int64, marked: Bool, isYou: Bool)] = []
        for turn in call.turns where whose(turn.person) {
            let from = geometry.x(start + turn.start / 3600)
            let to = max(geometry.x(start + turn.end / 3600), from + least)
            let marked = scene.isMarked(.turn(call.id, turn.id))
            if let last = runs.last, !marked, !last.marked,
                from < last.end + LineGeometry.between(CGFloat(4), 1, near)
            {
                runs[runs.count - 1].end = max(last.end, to)
            } else {
                runs.append((from, to, turn.id, marked, turn.person == 0))
            }
        }
        let height = LineGeometry.between(
            LineGeometry.between(Brand.Line.dayCallWave, Brand.Line.weekCallWave, zoom.week),
            Brand.Line.laneWave, near)
        let limit = near > 0.5 ? CGFloat.infinity : end
        for run in runs where run.end > 0 && run.start < geometry.width {
            let color: Color =
                run.isYou
                ? run.marked ? Brand.Color.accent : Brand.Color.listening
                : run.marked ? Brand.Color.textPrimary : Brand.Color.textTertiary
            context.stroke(
                LineWave.path(
                    from: run.start, to: min(run.end, limit), base: y,
                    height: height * (run.marked ? Brand.Line.litGrowth : 1),
                    seed: Double(run.seed % 997) + 3,
                    tightness: LineGeometry.between(Brand.Line.callTightness, 1, near)),
                with: .color(color),
                style: stroke(
                    run.marked
                        ? Brand.Line.litStroke
                        : LineGeometry.between(
                            Brand.Line.farStroke, Brand.Line.laneStroke, near)))
        }
    }

    private func draw(
        _ event: LineEvent, on day: LineDay, base: CGFloat, opacity: Double,
        _ context: GraphicsContext
    ) {
        guard opacity > 0 else { return }
        var context = context
        context.opacity = opacity
        let height = LineGeometry.between(
            Brand.Line.callHeight, Brand.Line.weekCallHeight, zoom.week)
        let start = geometry.x(day.hour(event.start))
        let box = CGRect(
            x: start, y: base - height / 2, width: geometry.x(day.hour(event.end)) - start,
            height: height)
        let marked = scene.isMarked(.event(event.id))
        context.stroke(
            Path(roundedRect: box, cornerRadius: Brand.Line.callRadius, style: .continuous),
            with: .color(marked ? Brand.Color.textSecondary : Brand.Color.textTertiary),
            style: StrokeStyle(lineWidth: Brand.Panel.edgeWidth, dash: Brand.Line.eventDash))
        guard zoom.week < 0.6 else { return }
        context.opacity = opacity * LineGeometry.unit(1 - zoom.week * 2)
        let next = day.events.map(\.start).filter { $0 > event.start }.min()
        title(
            event.title, over: box,
            until: next.map { geometry.x(day.hour($0)) - Brand.Line.titleGap }
                ?? geometry.right + Brand.Line.margin - Brand.Line.titleGap * 2, marked, context)
    }

    private func draw(
        caret x: CGFloat, base: CGFloat, opacity: Double, _ context: GraphicsContext
    ) {
        guard opacity > 0 else { return }
        var context = context
        context.opacity = opacity
        let height = LineGeometry.between(
            Brand.Line.caretHeight, Brand.Line.weekCaretHeight, zoom.week)
        context.fill(
            Path(
                roundedRect: CGRect(
                    x: x - Brand.Line.caretWidth / 2, y: base - height / 2,
                    width: Brand.Line.caretWidth, height: height),
                cornerRadius: Brand.Line.caretWidth / 2),
            with: .color(Brand.Color.textPrimary))
    }

    private func mark(_ hit: LineHit, _ context: GraphicsContext) {
        guard let index = scene.days.firstIndex(where: { $0.day == hit.day }), zoom.dim > 0
        else { return }
        var context = context
        context.opacity = zoom.dim
        let center = CGPoint(
            x: geometry.x(scene.days[index].hour(hit.at)), y: geometry.base(index))
        dot(center, size: Brand.Line.hitHalo, color: Brand.Color.picked, context)
        dot(center, size: Brand.Line.hitDot, color: Brand.Color.accent, context)
    }

    private func dot(
        _ center: CGPoint, size: CGFloat, color: Color, _ context: GraphicsContext
    ) {
        context.fill(
            Path(
                ellipseIn: CGRect(
                    x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)),
            with: .color(color))
    }

    private func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

extension HistoryRow {
    // ADR 0011 D403
    fileprivate var durationSeed: Int { Int(duration.seconds * 10) % 997 + wordCount }
}
