import SwiftUI

/// The voices in a meeting as four lines (0.31, as the approved picture draws them): on the live screen, the sample meeting and after a meeting, where they
/// run down into the project's line. They move with what's heard; still with Reduce Motion, and never more than 15 times a second.
struct PicWave: View {
    /// Running down to a point on the right.
    var settling = false
    /// 0 to 1, read for each frame. Nil: a slow breath.
    var loudness: (@MainActor () -> Double)? = nil
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var still

    private static let shape: [(a: Double, f: Double, p: Double)] = [(1, 2.1, 0.2), (0.72, 2.6, 1.5), (-0.8, 1.9, 0.7), (-0.5, 3.1, 0.3)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: still || paused)) { ctx in
            let t = still ? 0 : ctx.date.timeIntervalSinceReferenceDate
            let loud = loudness.map { min(1, max(0, $0())) }
            Canvas { c, size in draw(&c, size, t, loud) }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ time: Double, _ loud: Double?) {
        let w = Double(size.width), h = Double(size.height)
        for (k, s) in Self.shape.enumerated() {
            let slow = k % 2 == 0 ? time * 0.63 : time * 0.79 + 1
            let breath = 0.86 + 0.14 * cos(slow)
            let size2 = loud.map { 0.35 + 0.65 * $0 } ?? 1
            let drift = loud == nil ? 0 : time * 0.9
            var p = Path()
            for i in 0...90 {
                let x = Double(i) / 90
                let e: Double
                if settling { e = pow(1 - x, 1.15) * (0.35 + 0.65 * (1 - exp(-9 * x))) } else { e = pow(max(0, sin(Double.pi * min(1, x * 1.02))), 1.3) }
                let angle = s.f * Double.pi * x * 1.5 + s.p + drift
                let y = h / 2 - s.a * e * breath * size2 * sin(angle) * h * 0.45
                let point = CGPoint(x: x * w, y: y)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            c.stroke(p, with: .color(Theme.voices[k].opacity(0.9)), lineWidth: CGFloat(3.2 - Double(k) * 0.5))
        }
    }
}

/// After a meeting: the voices run into the project's line, from now to what's next.
struct SettledLine: View {
    let line: PicLine
    var landed = true

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, join = w * 0.46, y: CGFloat = 65
            let now = join + 7, was = join - 14 + w * 0.25, next = join - 14 + w * 0.46
            let ahead = line.points.filter { $0.kind == .next || $0.kind == .late }.first
            let before = line.points.first { $0.kind == .was }
            ZStack(alignment: .topLeading) {
                PicWave(settling: true).frame(width: join, height: 130)
                Canvas { c, size in
                    let ink = Theme.onAccent
                    var path = Path(); path.move(to: CGPoint(x: join - 14, y: y)); path.addLine(to: CGPoint(x: now, y: y))
                    c.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    var on = Path(); on.move(to: CGPoint(x: now, y: y)); on.addLine(to: CGPoint(x: size.width - 4, y: y))
                    c.stroke(on, with: .color(Theme.inkFaint), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 9]))
                    func dot(_ x: CGFloat, _ r: CGFloat, _ o: Double) { c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(ink.opacity(o))) }
                    dot(now, 19, 0.2); dot(now, 10, 1)
                    func diamond(_ x: CGFloat, _ r: CGFloat) -> Path {
                        var d = Path(); d.move(to: CGPoint(x: x, y: y - r)); d.addLine(to: CGPoint(x: x + r, y: y)); d.addLine(to: CGPoint(x: x, y: y + r)); d.addLine(to: CGPoint(x: x - r, y: y)); d.closeSubpath(); return d
                    }
                    if before != nil {
                        c.fill(diamond(was, 10), with: .color(Theme.ground))
                        c.stroke(diamond(was, 10), with: .color(Theme.inkFaint), style: StrokeStyle(lineWidth: 2.5, dash: [3, 4]))
                        var arc = Path(); arc.move(to: CGPoint(x: was, y: y - 14))
                        arc.addCurve(to: CGPoint(x: next, y: y - 17), control1: CGPoint(x: was + 10, y: y - 44), control2: CGPoint(x: next - 14, y: y - 44))
                        c.stroke(arc, with: .color(ink), lineWidth: 3)
                        var tip = Path(); tip.move(to: CGPoint(x: next - 9, y: y - 21)); tip.addLine(to: CGPoint(x: next, y: y - 17)); tip.addLine(to: CGPoint(x: next + 1, y: y - 27))
                        c.stroke(tip, with: .color(ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    if ahead != nil { c.fill(diamond(next, 12), with: .color(Theme.ground)); c.stroke(diamond(next, 12), with: .color(ink), lineWidth: 3.5) }
                }
                .opacity(landed ? 1 : 0)
                Group {
                    Text("Today").font(Theme.Pic.lineDate).foregroundStyle(Theme.ink).position(x: now + 14, y: y + 29)
                    if let before, w > 400 { Text(day(before.date)).font(Theme.Pic.lineDate).strikethrough().foregroundStyle(Theme.ink.opacity(0.7)).position(x: was, y: y + 29) }
                    if let ahead {
                        VStack(spacing: 1) {
                            Text(day(ahead.date)).font(Theme.Pic.lineDate).foregroundStyle(Theme.ink)
                            Text(ahead.word).font(Theme.Pic.lineWord).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                        }
                        .frame(width: 110).position(x: min(next, w - 34), y: y + 38)
                    }
                }
                .opacity(landed ? 1 : 0)
            }
        }
        .frame(height: 130)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.points.last { $0.kind == .next || $0.kind == .late }.map { "Next, \(day($0.date)): \($0.word)" } ?? "No dates ahead yet")
    }

    private func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
}
