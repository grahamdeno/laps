import SwiftUI

/// What Jonas is doing right now, and for how long (0.78): one line wherever an answer is on its way.
struct WorkingLine: View {
    let text: String
    /// When it started. Nil: since this line appeared.
    var since: Date? = nil
    var quiet = false
    @State private var shown = Date()

    var body: some View {
        HStack(spacing: 11) {
            StatusMark().frame(width: 30, height: 30).accessibilityHidden(true)
            // The time comes right after the words, and goes with them onto a second line (0.81).
            TimelineView(.periodic(from: since ?? shown, by: 1)) { c in
                let words = Text(text).font(Theme.Pic.plain).foregroundColor(quiet ? Theme.inkSecondary : Theme.ink)
                let time = Text("\u{2002}" + Self.time(c.date.timeIntervalSince(since ?? shown)).replacingOccurrences(of: " ", with: "\u{00A0}")).font(Theme.Pic.sub.monospacedDigit()).foregroundColor(Theme.inkSecondary)
                (words + time).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel(text)   // a clock read out every second is noise
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    /// "8s", "1m 5s".
    static func time(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
    }
}

/// The small moving picture beside it (number 11, "Connecting thoughts", chosen 2027-01-01): one thought splits into five, each reaches for the next and swells as it's touched, and they fold back into one.
/// Three shapes in turn. Still, and already connected, with Reduce Motion.
struct StatusMark: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var began = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: still)) { c in
            let t = still ? 2.4 : max(0, c.date.timeIntervalSince(began))
            Canvas { g, size in
                let k = min(size.width, size.height) / 44
                g.scaleBy(x: k, y: k)
                for p in ThoughtWeb.pieces(at: t) { g.fill(p, with: .color(Theme.link)) }
            }
        }
    }
}

/// The shape at a moment, in a box 44 wide.
enum ThoughtWeb {
    struct Node: Equatable { var x: Double; var y: Double; var r: Double }
    static let round = 3.8
    private static let places: [[(Double, Double)]] = [[(7, 29), (16, 12), (25, 26), (38, 11), (37, 35)], [(9, 11), (21, 20), (8, 34), (37, 13), (32, 35)], [(22, 7), (37, 18), (31, 36), (13, 36), (7, 18)]]
    private static let links: [[(Int, Int)]] = [[(0, 1), (1, 2), (2, 3), (2, 4)], [(0, 1), (1, 2), (1, 3), (1, 4)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0)]]
    private static let start = 0.42

    private static func clamp(_ x: Double) -> Double { max(0, min(1, x)) }
    private static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    private static func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private static func outward(_ x: Double) -> Double { let c = 1.5, u = x - 1; return 1 + (c + 1) * u * u * u + c * u * u }
    private static func inward(_ x: Double) -> Double { let c = 1.1; return (c + 1) * x * x * x - c * x * x }
    private static func spring(_ u: Double) -> Double { u < 0 ? 0 : exp(-5.5 * u) * sin(13 * u) }

    static func nodes(at time: Double) -> [Node] {
        let n = Int(time / round) % 3, t = time.truncatingRemainder(dividingBy: round)
        let link = links[n], step = 1.55 / Double(link.count)
        let gather = clamp((t - 2.75) / 0.75), gone = inward(gather)
        let turn = (t - 1.9) * 0.05 + gone * 1.1, c = cos(turn), s = sin(turn)
        let calm = clamp(t / 0.8) * (1 - clamp(gather * 2))
        var out: [Node] = []
        for (i, p) in places[n].enumerated() {
            let o = outward(clamp((t - Double(i) * 0.035) / 0.55))
            let k = max(0, min(1.12, o)) * (1 - gone)
            var hit = i == 0 ? spring(t - start) : 0
            for (j, l) in link.enumerated() where l.1 == i { hit += spring(t - start - Double(j + 1) * step + 0.05) }
            let wave = sin(time * 2.1 + Double(i) * 1.7) * 0.45 * calm
            let dx = (p.0 - 22) * k, dy = (p.1 - 22) * k
            let r = mix(7.2, 3.5, pow(clamp(abs(k) * 1.15), 0.6)) + hit * 2.2
            out.append(Node(x: 22 + dx * c - dy * s + wave * 0.5, y: 22 + dx * s + dy * c + wave, r: max(1.5, r)))
        }
        return out
    }

    static func pieces(at time: Double) -> [Path] {
        let n = Int(time / round) % 3, t = time.truncatingRemainder(dividingBy: round)
        let link = links[n], step = 1.55 / Double(link.count), all = nodes(at: time)
        let gather = clamp((t - 2.75) / 0.75), gone = inward(gather)
        var out: [Path] = []
        func add(_ p: Path) { out.append(p) }
        if t < 0.3 || gather > 0.9 {
            let u = t < 0.3 ? t : t - round
            let b = 1 + 0.14 * exp(-abs(u) * 14) * cos(u * 22)
            add(dot(Node(x: 22, y: 22, r: max(0.1, 7.2 * b * (t < 0.3 ? 1 - clamp(t / 0.3) : 1)))))
        }
        for (j, l) in link.enumerated() {
            let p = ease(clamp((t - start - Double(j) * step) / (step + 0.06)))
            guard p > 0 else { continue }
            let a = all[l.0], b = all[l.1], w = 1.25 * (1 + 0.5 * sin(.pi * p)) * (1 - gone * 0.3)
            if p < 1 {
                let tip = Node(x: mix(a.x, b.x, p), y: mix(a.y, b.y, p), r: mix(2.6, 2, p))
                if let k = neck(a, tip, w * 0.9) { add(k) }
                add(dot(tip))
            } else if let k = neck(a, b, w) { add(k) }
        }
        for a in all { add(dot(a)) }
        return out
    }

    private static func dot(_ n: Node) -> Path { Path(ellipseIn: CGRect(x: n.x - n.r, y: n.y - n.r, width: n.r * 2, height: n.r * 2)) }

    /// Two dots joined the way two drops are: wide where it leaves each, narrow between.
    private static func neck(_ a: Node, _ b: Node, _ w: Double) -> Path? {
        let dx = b.x - a.x, dy = b.y - a.y, d = hypot(dx, dy)
        guard d > 0.5 else { return nil }
        let ux = dx / d, uy = dy / d, nx = -uy, ny = ux, s = 0.82, c = (1 - s * s).squareRoot()
        func edge(_ n: Node, _ side: Double, _ along: Double) -> CGPoint {
            CGPoint(x: n.x + side * nx * n.r * s + along * ux * n.r * c, y: n.y + side * ny * n.r * s + along * uy * n.r * c)
        }
        let q = min(d * 0.5, a.r * 1.7), r = min(d * 0.5, b.r * 1.7)
        let p1 = CGPoint(x: a.x + ux * q, y: a.y + uy * q), p2 = CGPoint(x: b.x - ux * r, y: b.y - uy * r)
        let mid = CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2)
        func off(_ p: CGPoint, _ side: Double) -> CGPoint { CGPoint(x: p.x + side * nx * w, y: p.y + side * ny * w) }
        var out = Path()
        out.move(to: edge(a, 1, 1))
        out.addQuadCurve(to: off(mid, 1), control: off(p1, 1))
        out.addQuadCurve(to: edge(b, 1, -1), control: off(p2, 1))
        out.addLine(to: edge(b, -1, -1))
        out.addQuadCurve(to: off(mid, -1), control: off(p2, -1))
        out.addQuadCurve(to: edge(a, -1, 1), control: off(p1, -1))
        out.closeSubpath()
        return out
    }
}
