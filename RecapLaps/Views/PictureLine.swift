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
    }
    var points: [Point]
    var moved: Bool { points.contains { $0.kind == .was } }

    static func build(_ line: ProjectLine, page: ProjectStatus?, now: Date = Date(), calendar: Calendar = .current) -> PicLine {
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
        for (n, a) in line.ahead.prefix(was == nil ? 2 : 1).enumerated() { out.append(Point(id: a.id, kind: a.late || (doubt && n == 0) ? .late : .next, date: a.date, word: a.text, itemID: a.itemID, key: a.key)) }
        return PicLine(points: out)
    }

    /// Where each point sits across the width.
    static func places(_ points: [Point]) -> [CGFloat] {
        let past = points.filter { $0.kind == .past }.count
        var p = 2 - past, f = 0
        return points.map { x in
            switch x.kind {
            case .past: defer { p += 1 }; return p == 0 ? 0.03 : 0.2
            case .now: return 0.4
            default: defer { f += 1 }; return f == 0 ? 0.6 : 0.8
            }
        }
    }
}

struct PicLineView: View {
    let line: PicLine
    var open: ((PicLine.Point) -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    private static func words(_ p: PicLine.Point) -> String { p.kind == .now ? "Today" : p.date.formatted(.dateTime.month(.abbreviated).day()) }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(line.points) { p in PicRow(p.word.isEmpty ? Self.words(p) : p.word, p.word.isEmpty ? "" : Self.words(p), warn: p.kind == .late) }
            }
        } else { drawn }
    }

    private var drawn: some View {
        GeometryReader { g in
            let w = g.size.width, at = PicLine.places(line.points), y: CGFloat = line.moved ? 56 : 34
            ZStack(alignment: .topLeading) {
                Canvas { c, size in Self.draw(line.points, at, y, &c, size) }
                ForEach(Array(line.points.enumerated()), id: \.element.id) { i, p in
                    let x = at[i] * w
                    // On a phone the second meeting's date would run into Today.
                    if !(p.kind == .past && i == 1 && w < 400) {
                        VStack(spacing: 1) {
                            Text(Self.words(p)).font(Theme.Pic.lineDate).strikethrough(p.kind == .was)
                                .foregroundStyle(p.kind == .late ? Theme.warning : Theme.ink).opacity(p.kind == .was ? 0.7 : 1)
                            if p.kind == .next || p.kind == .late { Text(p.word).font(Theme.Pic.lineWord).foregroundStyle(Theme.inkSecondary).lineLimit(1).frame(maxWidth: w * 0.24) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: max(w * 0.24, 72))
                        .position(x: min(max(x, 26), w - 30), y: y + 38)
                        .accessibilityHidden(true)
                    }
                    if p.kind != .now {
                        Button { open?(p) } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).disabled(open == nil || p.kind == .was)
                            .frame(width: 48, height: 60).position(x: x, y: y + 8)
                            .accessibilityLabel(p.kind == .past ? "Meeting, \(Self.words(p)): \(p.word)" : p.kind == .was ? "It was \(Self.words(p))" : "\(p.kind == .late ? (p.date < Date() ? "Was due" : "In doubt") : "Next"), \(Self.words(p)): \(p.word)")
                    }
                }
            }
        }
        .frame(height: line.moved ? 112 : 92)
        .accessibilityElement(children: .contain)
    }

    static func draw(_ points: [PicLine.Point], _ at: [CGFloat], _ y: CGFloat, _ c: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, now = w * 0.4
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
        if let a = points.firstIndex(where: { $0.kind == .was }), a + 1 < points.count {
            let from = at[a] * w, to = at[a + 1] * w
            var arc = Path()
            arc.move(to: CGPoint(x: from, y: y - 14))
            arc.addCurve(to: CGPoint(x: to, y: y - 17), control1: CGPoint(x: from + 10, y: y - 44), control2: CGPoint(x: to - 14, y: y - 44))
            c.stroke(arc, with: .color(Theme.line), lineWidth: 3)
            var tip = Path()
            tip.move(to: CGPoint(x: to - 9, y: y - 21)); tip.addLine(to: CGPoint(x: to, y: y - 17)); tip.addLine(to: CGPoint(x: to + 1, y: y - 27))
            c.stroke(tip, with: .color(Theme.line), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        for (i, p) in points.enumerated() {
            let x = at[i] * w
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
