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
            Text(text).font(Theme.Pic.plain).foregroundStyle(quiet ? Theme.inkSecondary : Theme.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            TimelineView(.periodic(from: since ?? shown, by: 1)) { c in
                Text(Self.time(c.date.timeIntervalSince(since ?? shown))).font(Theme.Pic.sub).monospacedDigit().foregroundStyle(Theme.inkSecondary).fixedSize()
            }
            .accessibilityHidden(true)   // a clock read out every second is noise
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

/// The small moving picture beside it: a whale, swimming and spouting. Still with Reduce Motion.
struct StatusMark: View {
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { c in
            let t = still ? 1.6 : c.date.timeIntervalSinceReferenceDate
            Canvas { g, size in Self.draw(&g, size, t) }
        }
    }

    private static func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: TimeInterval) {
        let k = min(size.width, size.height) / 44, ink = GraphicsContext.Shading.color(Theme.link)
        g.scaleBy(x: k, y: k)
        let swim = sin(t * 2 * .pi / 2.6), flick = sin(t * 2 * .pi / 1.3)
        // The whole whale rises and falls.
        g.translateBy(x: 22, y: 26 - swim * 1.8)
        g.rotate(by: .degrees(swim * 3))
        g.translateBy(x: -22, y: -26)
        var body = Path()
        body.move(to: CGPoint(x: 5, y: 25))
        body.addCurve(to: CGPoint(x: 19, y: 14), control1: CGPoint(x: 5, y: 18), control2: CGPoint(x: 11, y: 14))
        body.addCurve(to: CGPoint(x: 36, y: 24), control1: CGPoint(x: 28, y: 14), control2: CGPoint(x: 32, y: 21))
        body.addCurve(to: CGPoint(x: 18, y: 34), control1: CGPoint(x: 33, y: 31), control2: CGPoint(x: 26, y: 34))
        body.addCurve(to: CGPoint(x: 5, y: 25), control1: CGPoint(x: 10, y: 34), control2: CGPoint(x: 5, y: 31))
        g.fill(body, with: ink)
        var tail = g
        tail.translateBy(x: 33, y: 25)
        tail.rotate(by: .degrees(flick * 15))
        tail.translateBy(x: -33, y: -25)
        var fin = Path()
        fin.move(to: CGPoint(x: 32, y: 26))
        fin.addCurve(to: CGPoint(x: 36, y: 16), control1: CGPoint(x: 36, y: 25), control2: CGPoint(x: 37, y: 21))
        fin.addCurve(to: CGPoint(x: 41, y: 21), control1: CGPoint(x: 39, y: 17), control2: CGPoint(x: 40, y: 19))
        fin.addCurve(to: CGPoint(x: 44, y: 18), control1: CGPoint(x: 42, y: 19), control2: CGPoint(x: 43, y: 18))
        fin.addCurve(to: CGPoint(x: 33, y: 30), control1: CGPoint(x: 44, y: 24), control2: CGPoint(x: 40, y: 29))
        tail.fill(fin, with: ink)
        g.fill(Path(ellipseIn: CGRect(x: 10.4, y: 21.4, width: 3.2, height: 3.2)), with: .color(Theme.ground))
        // Every other rise, a spout.
        let p = (t / 2.6).truncatingRemainder(dividingBy: 1), up = min(1, max(0, (p - 0.45) / 0.15)), gone = min(1, max(0, (p - 0.75) / 0.15))
        guard up > 0, gone < 1 else { return }
        var spout = Path()
        let top = 11 - 5 * up
        spout.move(to: CGPoint(x: 17, y: 11)); spout.addLine(to: CGPoint(x: 17, y: top))
        spout.addQuadCurve(to: CGPoint(x: 17 - 5 * up, y: top - 1), control: CGPoint(x: 17 - 3 * up, y: top - 4))
        spout.move(to: CGPoint(x: 17, y: top))
        spout.addQuadCurve(to: CGPoint(x: 17 + 5 * up, y: top - 1), control: CGPoint(x: 17 + 3 * up, y: top - 4))
        g.opacity = 1 - gone
        g.stroke(spout, with: ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }
}
