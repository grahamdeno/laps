import SwiftUI

/// The icon's wave, drawn live (0.9.7): it rises with the user's voice, moves with Jonas's words, and lights its points
/// one by one while an answer is coming. Decoration only: the words beside it say the same, VoiceOver skips it, and
/// with Reduce Motion on it holds still. Never on the meeting screen.
struct JonasWave: View {
    enum Mood { case resting, listening, thinking, speaking }

    var mood: Mood = .resting
    /// How loud it is now, 0 to 1. Read for each frame.
    var loudness: @MainActor () -> Double = { 0 }
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var motion = WaveMotion()
    /// At rest it stops while a meeting records (it may be under the meeting screen) and in Low Power Mode.
    @State private var saving = false

    var body: some View {
        TimelineView(.animation(minimumInterval: mood == .resting ? 1.0 / 15.0 : 1.0 / 30.0, paused: still || (mood == .resting && saving))) { context in
            let frame = still ? WaveFrame() : motion.next(at: context.date.timeIntervalSinceReferenceDate, mood: mood, loudness: loudness())
            Canvas { canvas, size in WaveDrawing.draw(frame, in: canvas, size: size) }
        }
        .accessibilityHidden(true)
        .task {
            while !Task.isCancelled {
                saving = VoiceTalk.meetingIsRecording || ProcessInfo.processInfo.isLowPowerModeEnabled
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }
}

/// One moment of the wave.
struct WaveFrame: Equatable {
    var time: Double = 0
    /// How tall it stands, 1 as in the icon.
    var height: Double = 1
    /// The point that's lit while thinking.
    var lit: Int?
}

/// Eases the height from frame to frame, so a loud word lifts the wave and it settles again.
@MainActor
final class WaveMotion {
    private var height = 0.6
    private var time = 0.0
    private var last: Double?

    func next(at now: Double, mood: JonasWave.Mood, loudness: Double) -> WaveFrame {
        let step = min(max(now - (last ?? now), 0), 0.1)
        last = now
        let target = Self.target(mood, loudness)
        // Up quickly, down slowly, like a voice.
        height += (target - height) * min(1, step * (target > height ? 14 : 4))
        time += step * (mood == .thinking ? 0.6 : 1)
        return WaveFrame(time: time, height: height, lit: mood == .thinking ? Int(now * 2.5) % WaveDrawing.pointCount : nil)
    }

    nonisolated static func target(_ mood: JonasWave.Mood, _ loudness: Double) -> Double {
        let l = min(max(loudness, 0), 1)
        switch mood {
        case .resting: return 0.85
        case .thinking: return 0.45
        case .listening, .speaking: return 0.3 + 0.8 * l
        }
    }
}

/// The shapes: three ribbons, four milestones on the top one, three points inside, and the threads between them.
enum WaveDrawing {
    private struct Ribbon {
        let frequency: Double, phase: Double, size: Double
    }

    private static let ribbons = [Ribbon(frequency: 1.05, phase: 0.3, size: 1),
                                  Ribbon(frequency: 1.45, phase: 2.2, size: 0.72),
                                  Ribbon(frequency: 0.8, phase: 4.1, size: 0.85)]
    private static let milestones: [Double] = [0.20, 0.40, 0.60, 0.80]
    private static let inside: [(x: Double, y: Double)] = [(0.428, -0.14), (0.547, 0.16), (0.674, -0.14)]
    /// Milestones are 0 to 3, inside points 4 to 6.
    private static let threads: [(Int, Int)] = [(0, 4), (1, 4), (4, 2), (4, 5), (5, 2), (5, 6), (6, 2), (6, 3), (1, 2), (5, 3)]
    static let pointCount = 7

    /// The wave's height at `v` along its length (0 to 1). `edge` is 1 for the ribbon's bright edge, 0 for the other.
    static func height(_ v: Double, ribbon i: Int, edge: Double, time: Double) -> Double {
        let r = ribbons[i]
        let drift: Double = 0.32 * sin(time * 0.9 + Double(i) * 1.7)
        let phase: Double = r.phase + drift
        let envelope: Double = pow(max(sin(Double.pi * v), 0), 1.6)
        let main: Double = sin(2 * Double.pi * r.frequency * v + phase + edge * 0.95) * (0.35 + 0.65 * edge)
        let ripple: Double = 0.10 * sin(4 * Double.pi * v + phase * 2)
        return r.size * envelope * (main + ripple)
    }

    /// The widest the wave gets for its height, near the icon's own shape: on a wide iPad it stays a wave in the middle
    /// instead of being pulled flat (0.9.8).
    static let widest: CGFloat = 3
    static func span(_ size: CGSize) -> (start: CGFloat, width: CGFloat) {
        let w = min(size.width, size.height * widest)
        return ((size.width - w) / 2, w)
    }

    static func draw(_ frame: WaveFrame, in canvas: GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let (start, width) = span(size)
        let middle = size.height * 0.5
        let reach = size.height * 0.40 * frame.height
        func at(_ v: Double, _ i: Int, _ edge: Double) -> CGPoint {
            CGPoint(x: start + width * v, y: middle + reach * height(v, ribbon: i, edge: edge, time: frame.time))
        }
        let colors: [Color] = [Theme.waveEdge, Theme.waveRose, Theme.waveMauve]
        let steps = 72
        for i in [2, 1, 0] {
            let top: [CGPoint] = (0...steps).map { at(Double($0) / Double(steps), i, 1) }
            let under: [CGPoint] = (0...steps).reversed().map { at(Double($0) / Double(steps), i, 0) }
            var body = Path()
            body.addLines(top + under)
            body.closeSubpath()
            let c = colors[i]
            let fade = Gradient(colors: [c.opacity(0), c.opacity(0.30), c.opacity(0.42), c.opacity(0.30), c.opacity(0)])
            canvas.fill(body, with: .linearGradient(fade, startPoint: CGPoint(x: start, y: 0), endPoint: CGPoint(x: start + width, y: 0)))
            var edge = Path()
            edge.addLines(top)
            canvas.stroke(edge, with: .color(c.opacity(0.10)), lineWidth: 9)
            canvas.stroke(edge, with: .color(c.opacity(0.16)), lineWidth: 5)
            canvas.stroke(edge, with: .color(c.opacity(0.95)), lineWidth: 1.6)
        }
        var points: [CGPoint] = milestones.map { at($0, 0, 1) }
        for p in inside { points.append(CGPoint(x: start + width * p.x, y: middle + reach * p.y)) }
        for (a, b) in threads {
            var line = Path()
            line.move(to: points[a])
            line.addLine(to: points[b])
            canvas.stroke(line, with: .color(Theme.wavePoint.opacity(0.5)), lineWidth: 1)
        }
        for (i, p) in points.enumerated() {
            // The third milestone is now: always the largest.
            let normal: CGFloat = i == 2 ? 5.2 : (i < 4 ? 3.2 : 2.4)
            let radius: CGFloat = frame.lit == i ? normal + 2 : normal
            let dim: Double = frame.lit == nil || frame.lit == i ? 1 : 0.55
            let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            canvas.fill(dot, with: .color(Theme.wavePoint.opacity(dim)))
        }
    }
}
