import SwiftUI

/// A project's line as the approved picture draws it (0.31): two meetings back, today, and the dates ahead. A date that moved leaves a faint mark where it
/// was, and an arrow to where it went.
struct PicLine: Equatable {
    struct Point: Equatable, Identifiable {
        enum Kind { case past, now, was, next, late }
        var id: String
        var kind: Kind
        var date: Date
        var word = ""
        var meetingID: UUID?
        var itemID: UUID?
        var key: String?
        /// More than one late date is one mark, "3 late" (0.47).
        var count = 1
    }
    var points: [Point]
    var moved: Bool { points.contains { $0.kind == .was } }

    static func build(_ line: ProjectLine, page: ProjectStatus?, afterMove: Int = 2, now: Date = Date(), calendar: Calendar = .current) -> PicLine {
        var out = line.past.suffix(2).map { Point(id: $0.id.uuidString, kind: .past, date: $0.date, word: $0.title, meetingID: $0.id) }
        out.append(Point(id: "now", kind: .now, date: now))
        let first = line.ahead.first
        var was: Date?
        if let id = first?.itemID, let it = page?.items.first(where: { $0.id == id }), let before = it.previousText {
            var old = it
            old.text = before
            was = MilestoneOrder.rows([old], calendar: calendar).first?.due
            if let w = was, let d = first?.date, calendar.isDate(w, inSameDayAs: d) { was = nil }
        }
        if let was { out.append(Point(id: "was", kind: .was, date: was)) }
        // The next date of a project in trouble is the one in doubt, until it's been moved.
        let doubt = was == nil && (page?.level == .atRisk || page?.level == .offTrack)
        // Late ones are one mark, at the newest of them, so the line and the list agree.
        let today = calendar.startOfDay(for: now)
        let late = MilestoneOrder.rows((page?.open(.milestone) ?? []).filter { $0.outOfPlan != true }, calendar: calendar).filter { $0.due.map { $0 < today } ?? false }
        if late.count > 1, let last = late.last, let due = last.due {
            out.append(Point(id: "late", kind: .late, date: due, itemID: last.item.id, count: late.count))
            for (n, a) in line.ahead.filter({ !$0.late }).prefix(2).enumerated() { out.append(Point(id: a.id, kind: doubt && n == 0 ? .late : .next, date: a.date, word: a.text, itemID: a.itemID, key: a.key)) }
            return PicLine(points: out)
        }
        for (n, a) in line.ahead.prefix(was == nil ? 2 : afterMove).enumerated() { out.append(Point(id: a.id, kind: a.late || (doubt && n == 0) ? .late : .next, date: a.date, word: a.text, itemID: a.itemID, key: a.key)) }
        return PicLine(points: out)
    }

    /// Where each point sits, in points across the width: days apart look days apart (0.31). A date far beyond the others is drawn nearer, with a break in
    /// the line, and two that would touch are kept readable.
    struct Places: Equatable { var at: [CGFloat]; var now: CGFloat; var breakAt: CGFloat? }

    static func places(_ points: [Point], width w: CGFloat) -> Places {
        guard let n = points.firstIndex(where: { $0.kind == .now }) else { return Places(at: points.map { _ in w / 2 }, now: w / 2) }
        let order = points.indices.sorted { points[$0].date != points[$1].date ? points[$0].date < points[$1].date : $0 < $1 }
        let lo = order.first == n ? w * 0.16 : max(10, w * 0.03), hi = order.last == n ? w * 0.6 : w * 0.93
        guard order.count > 1 else { return Places(at: [w * 0.4], now: w * 0.4) }
        var gaps = zip(order, order.dropFirst()).map { max(points[$1].date.timeIntervalSince(points[$0].date) / 86_400, 0.5) }
        var broken: Int?
        if let far = gaps.indices.max(by: { gaps[$0] < gaps[$1] }), gaps.count > 1 {
            let rest = gaps.reduce(0, +) - gaps[far]
            if gaps[far] > 45, gaps[far] > rest * 2.5 { gaps[far] = rest * 0.6; broken = far }
        }
        let span = gaps.reduce(0, +)
        var x = [lo]
        for g in gaps { x.append(x[x.count - 1] + (hi - lo) * g / span) }
        /// Room for two dates side by side; a mark with no words needs less.
        func room(_ a: Int, _ b: Int) -> CGFloat {
            func bare(_ i: Int) -> Bool { w < 400 && (points[i].kind == .was || (points[i].kind == .past && i == 1)) }
            return min(bare(order[a]) || bare(order[b]) ? 28 : 62, (hi - lo) / CGFloat(order.count - 1))
        }
        for k in 1..<x.count { x[k] = max(x[k], x[k - 1] + room(k - 1, k)) }
        x[x.count - 1] = min(x[x.count - 1], hi)
        for k in stride(from: x.count - 2, through: 0, by: -1) { x[k] = max(lo, min(x[k], x[k + 1] - room(k, k + 1))) }
        var at = [CGFloat](repeating: 0, count: points.count)
        for (k, i) in order.enumerated() { at[i] = x[k] }
        return Places(at: at, now: at[n], breakAt: broken.map { (x[$0] + x[$0 + 1]) / 2 })
    }
}

struct PicLineView: View {
    let line: PicLine
    var open: ((PicLine.Point) -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    private static func words(_ p: PicLine.Point) -> String { p.kind == .now ? "Today" : p.count > 1 ? "\(p.count) dates late" : p.date.formatted(.dateTime.month(.abbreviated).day()) }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(line.points) { p in PicRow(p.word.isEmpty ? Self.words(p) : p.word, p.word.isEmpty ? "" : Self.words(p), warn: p.kind == .late) }
            }
        } else { drawn }
    }

    private var drawn: some View {
        GeometryReader { g in
            let w = g.size.width, places = PicLine.places(line.points, width: w), at = places.at, y: CGFloat = line.moved ? 56 : 34
            ZStack(alignment: .topLeading) {
                Canvas { c, size in Self.draw(line.points, places, y, &c, size) }
                ForEach(Array(line.points.enumerated()), id: \.element.id) { i, p in
                    let x = at[i]
                    // On a phone the second meeting's date would run into Today, and the old date into the new one.
                    if !(w < 400 && (p.kind == .was || (p.kind == .past && i == 1))) {
                        let wordRoom = Self.room(i, at, line.points, w)
                        // A long name under a date near an end of the line starts, or stops, at the date instead of running off the card (0.34.1).
                        let wide = max(wordRoom, 72), named = p.kind == .next || p.kind == .late
                        let atStart = named && x - wide / 2 < 0, atEnd = named && !atStart && x + wide / 2 > w
                        let side: HorizontalAlignment = atStart ? .leading : atEnd ? .trailing : .center
                        VStack(alignment: side, spacing: 1) {
                            Text(Self.words(p)).font(Theme.Pic.lineDate).strikethrough(p.kind == .was)
                                .foregroundStyle(p.kind == .late ? Theme.warning : Theme.ink).opacity(p.kind == .was ? 0.7 : 1)
                            if (p.kind == .next || p.kind == .late), i == line.points.count - 1, line.points.filter({ $0.kind == .next || $0.kind == .late }).count > 1 {
                                // The second date's name whole, or not at all: it's in the list under the line.
                                ViewThatFits(in: .horizontal) {
                                    Text(p.word).font(Theme.Pic.lineWord).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                                    Color.clear.frame(width: 1, height: 1)
                                }
                                .frame(maxWidth: wordRoom)
                            } else if p.kind == .next || p.kind == .late { Text(p.word).font(Theme.Pic.lineWord).foregroundStyle(Theme.inkSecondary).lineLimit(1).frame(maxWidth: wordRoom) }
                            // What a dot is.
                            if p.kind == .past { Text("Meeting").font(Theme.Pic.lineWord).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        // Every date starts at the same height, with a name under it or not.
                        .frame(width: wide, height: 34, alignment: Alignment(horizontal: side, vertical: .top))
                        .position(x: atStart ? max(x - 26, 0) + wide / 2 : atEnd ? min(x + 26, w) - wide / 2 : min(max(x, 26), w - 30), y: y + 38)
                        .accessibilityHidden(true)
                    }
                    if p.kind != .now {
                        Button { open?(p) } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).disabled(open == nil || p.kind == .was)
                            .frame(width: 48, height: 60).position(x: x, y: y + 8)
                            .accessibilityLabel(p.count > 1 ? "\(p.count) late dates. Opens the newest" : p.kind == .past ? "Meeting, \(Self.words(p)): \(p.word)" : p.kind == .was ? "It was \(Self.words(p))" : "\(p.kind == .late ? (p.date < Date() ? "Was due" : "In doubt") : "Next"), \(Self.words(p)): \(p.word)")
                    }
                }
            }
        }
        .frame(height: line.moved ? 112 : 92)
        .accessibilityElement(children: .contain)
    }

    /// How wide the words under a date can be before they meet the next ones.
    private static func room(_ i: Int, _ at: [CGFloat], _ points: [PicLine.Point], _ w: CGFloat) -> CGFloat {
        let near = points.indices.filter { $0 != i && !(w < 400 && (points[$0].kind == .was || (points[$0].kind == .past && $0 == 1))) }.map { abs(at[$0] - at[i]) }.min() ?? w
        return min(w * 0.24, max(near - 4, 50))
    }

    static func draw(_ points: [PicLine.Point], _ places: PicLine.Places, _ y: CGFloat, _ c: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, now = places.now, at = places.at
        func stroke(_ a: CGFloat, _ b: CGFloat, _ color: Color, _ style: StrokeStyle) {
            var p = Path(); p.move(to: CGPoint(x: a, y: y)); p.addLine(to: CGPoint(x: b, y: y)); c.stroke(p, with: .color(color), style: style)
        }
        func dot(_ x: CGFloat, _ r: CGFloat, _ color: Color) { c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color)) }
        func diamond(_ x: CGFloat, _ r: CGFloat) -> Path {
            var d = Path()
            d.move(to: CGPoint(x: x, y: y - r)); d.addLine(to: CGPoint(x: x + r, y: y)); d.addLine(to: CGPoint(x: x, y: y + r)); d.addLine(to: CGPoint(x: x - r, y: y)); d.closeSubpath()
            return d
        }
        stroke(8, now, Theme.line, StrokeStyle(lineWidth: 5, lineCap: .round))
        stroke(now, w - 8, Theme.inkFaint, StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 9]))
        if let b = places.breakAt {
            stroke(b - 8, b + 8, Theme.surface, StrokeStyle(lineWidth: 8))
            for d: CGFloat in [-5, 4] {
                var p = Path(); p.move(to: CGPoint(x: b + d - 3, y: y + 10)); p.addLine(to: CGPoint(x: b + d + 4, y: y - 10))
                c.stroke(p, with: .color(Theme.inkSecondary), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        if let a = points.firstIndex(where: { $0.kind == .was }), a + 1 < points.count {
            let from = at[a], to = at[a + 1], way: CGFloat = to < from ? -1 : 1
            var arc = Path()
            arc.move(to: CGPoint(x: from, y: y - 14))
            arc.addCurve(to: CGPoint(x: to, y: y - 17), control1: CGPoint(x: from + 10 * way, y: y - 44), control2: CGPoint(x: to - 14 * way, y: y - 44))
            c.stroke(arc, with: .color(Theme.line), lineWidth: 3)
            var tip = Path()
            tip.move(to: CGPoint(x: to - 9 * way, y: y - 21)); tip.addLine(to: CGPoint(x: to, y: y - 17)); tip.addLine(to: CGPoint(x: to + way, y: y - 27))
            c.stroke(tip, with: .color(Theme.line), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        for (i, p) in points.enumerated() {
            let x = at[i]
            switch p.kind {
            case .past: dot(x, 8, Theme.line)
            case .now: dot(x, 19, Theme.line.opacity(0.2)); dot(x, 10, Theme.line)
            case .was: c.fill(diamond(x, 10), with: .color(Theme.surface)); c.stroke(diamond(x, 10), with: .color(Theme.inkFaint), style: StrokeStyle(lineWidth: 2.5, dash: [3, 4]))
            case .next, .late:
                c.fill(diamond(x, 12), with: .color(Theme.surface))
                c.stroke(diamond(x, 12), with: .color(p.kind == .late ? Theme.warning : Theme.line), lineWidth: 3.5)
            }
        }
    }
}
