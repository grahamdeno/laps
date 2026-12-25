import SwiftUI

/// The icon's wave, drawn live (0.9.7; the icon's own ribbons since the redraw of 2026-12-25): it rises with the
/// user's voice, ripples with Jonas's words, and lights its points one by one while an answer is coming. Decoration
/// only: the words beside it say the same, VoiceOver skips it, and with Reduce Motion on it holds still. Never on the
/// meeting screen. The ribbons are shaded by `JonasWave.metal`; the points and threads are drawn here.
struct JonasWave: View {
    enum Mood { case resting, listening, thinking, speaking }

    var mood: Mood = .resting
    /// How loud it is now, 0 to 1. Read for each frame.
    var loudness: @MainActor () -> Double = { 0 }
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var look
    @State private var motion = WaveMotion()
    /// At rest it stops while a meeting records (it may be under the meeting screen) and in Low Power Mode.
    @State private var saving = false

    var body: some View {
        GeometryReader { space in
            let size = CGSize(width: WaveDrawing.width(in: space.size), height: space.size.height)
            TimelineView(.animation(minimumInterval: mood == .resting ? 1.0 / 15.0 : 1.0 / 30.0, paused: still || (mood == .resting && saving))) { context in
                let frame = still ? WaveFrame() : motion.next(at: context.date.timeIntervalSinceReferenceDate, mood: mood, loudness: loudness())
                let shape = WaveShape(frame, size: size)
                ZStack {
                    Rectangle().fill(Theme.waveRose)
                        .colorEffect(ShaderLibrary.jonasRibbons(.float2(size), .floatArray(shape.curves), .float(look == .dark ? 1 : 0),
                                                                .color(Theme.waveEdge), .color(Theme.waveRose)))
                    Canvas { canvas, _ in WaveDrawing.draw(shape, lit: frame.lit, glowing: look == .dark, in: canvas) }
                }
            }
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity)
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
    /// How strongly the voice ripples along it, 0 to 1.
    var ripple: Double = 0
    /// The point that's lit while thinking.
    var lit: Int?
}

/// Eases the wave from frame to frame, so a loud word lifts it and it settles again.
@MainActor
final class WaveMotion {
    private var height = 0.6
    private var ripple = 0.0
    private var time = 0.0
    private var last: Double?
    private var thinkingSince: Double?
    /// The points from left to right.
    nonisolated static let order = [0, 1, 4, 5, 2, 6, 3]

    func next(at now: Double, mood: JonasWave.Mood, loudness: Double) -> WaveFrame {
        let step = min(max(now - (last ?? now), 0), 0.1)
        last = now
        let target = Self.target(mood, loudness)
        // Up quickly, down slowly, like a voice.
        height += (target - height) * min(1, step * (target > height ? 12 : 4))
        let voice = mood == .listening || mood == .speaking ? min(max(loudness, 0), 1) : 0
        ripple += (voice - ripple) * min(1, step * (voice > ripple ? 10 : 4))
        // Time only adds up: speed never multiplies it, or a change in the voice would make the ripples jump.
        time += step * (mood == .thinking ? 0.6 : 1)
        guard mood == .thinking else {
            thinkingSince = nil
            return WaveFrame(time: time, height: height, ripple: ripple)
        }
        let since = thinkingSince ?? now
        thinkingSince = since
        return WaveFrame(time: time, height: height, ripple: ripple, lit: Self.order[Int(max(now - since, 0) / 0.5) % Self.order.count])
    }

    nonisolated static func target(_ mood: JonasWave.Mood, _ loudness: Double) -> Double {
        let l = min(max(loudness, 0), 1)
        switch mood {
        case .resting: return 0.85
        case .thinking: return 0.55
        case .listening, .speaking: return 0.38 + 0.54 * l
        }
    }
}

/// A smooth curve through points, worked out once and read many times (a natural cubic spline).
struct WaveCurve {
    private let x: [Double], y: [Double], bend: [Double]

    /// Points as drawn over the icon: 1080 across, 320 the line it rests on.
    init(_ points: [(Double, Double)]) {
        let x = points.map { $0.0 / 1080 }, y = points.map { ($0.1 - 320) / 1080 }
        let n = x.count
        var bend = [Double](repeating: 0, count: n), carry = [Double](repeating: 0, count: n)
        for i in 1..<(n - 1) {
            let share = (x[i] - x[i - 1]) / (x[i + 1] - x[i - 1])
            let p = share * bend[i - 1] + 2
            bend[i] = (share - 1) / p
            let turn = (y[i + 1] - y[i]) / (x[i + 1] - x[i]) - (y[i] - y[i - 1]) / (x[i] - x[i - 1])
            carry[i] = (6 * turn / (x[i + 1] - x[i - 1]) - share * carry[i - 1]) / p
        }
        bend[n - 1] = 0
        for i in stride(from: n - 2, through: 0, by: -1) { bend[i] = bend[i] * bend[i + 1] + carry[i] }
        self.x = x
        self.y = y
        self.bend = bend
    }

    func callAsFunction(_ at: Double) -> Double {
        let v = min(max(at, 0), 1)
        var i = 0
        while i < x.count - 2 && v > x[i + 1] { i += 1 }
        let h = x[i + 1] - x[i], a = (x[i + 1] - v) / h, b = (v - x[i]) / h
        return a * y[i] + b * y[i + 1] + ((a * a * a - a) * bend[i] + (b * b * b - b) * bend[i + 1]) * h * h / 6
    }
}

/// The shapes: three ribbons, four milestones on the front one, three points inside, and the threads between them.
enum WaveDrawing {
    /// Each ribbon's bright edge and soft edge, front ribbon first, traced from the icon.
    private static let ribbons: [(bright: WaveCurve, soft: WaveCurve)] = [
        (WaveCurve([(0, 320), (90, 366), (195, 392), (262, 358), (330, 256), (430, 105), (550, 27), (660, 90), (760, 190), (880, 258), (990, 304), (1080, 320)]),
         WaveCurve([(0, 320), (110, 346), (195, 362), (270, 376), (350, 360), (470, 316), (600, 268), (720, 238), (810, 243), (900, 284), (1000, 314), (1080, 320)])),
        (WaveCurve([(0, 320), (100, 262), (210, 219), (290, 243), (370, 335), (470, 478), (570, 528), (670, 470), (780, 380), (890, 331), (990, 348), (1080, 320)]),
         WaveCurve([(0, 320), (110, 266), (225, 248), (330, 268), (450, 328), (590, 384), (720, 372), (850, 322), (960, 300), (1080, 320)])),
        (WaveCurve([(0, 320), (90, 287), (170, 270), (250, 296), (330, 380), (440, 530), (575, 610), (700, 545), (800, 425), (900, 358), (990, 338), (1080, 320)]),
         WaveCurve([(0, 320), (100, 276), (190, 262), (270, 290), (350, 372), (460, 480), (570, 522), (660, 470), (720, 390), (780, 296), (890, 232), (1000, 274), (1080, 320)]))
    ]
    static let milestones: [Double] = [196.0 / 1080, 430.0 / 1080, 660.0 / 1080, 889.0 / 1080]
    static let inside: [(x: Double, y: Double)] = [(468.0 / 1080, -40.0 / 1080), (596.0 / 1080, 54.0 / 1080), (730.0 / 1080, -50.0 / 1080)]
    /// Milestones are 0 to 3, inside points 4 to 6.
    private static let threads: [(Int, Int)] = [(0, 4), (1, 4), (4, 2), (4, 5), (5, 2), (5, 6), (6, 2), (6, 3), (1, 2), (5, 3)]

    /// The widest the wave gets for its height, the icon's own shape: on a wide iPad it stays a wave in the middle.
    static func width(in space: CGSize) -> CGFloat { max(min(space.width, space.height * 1.6), 0) }

    /// A slow drift, and ripples that travel along the wave with the voice. Nothing at either end.
    static func sway(_ v: Double, ribbon: Double, time: Double, ripple: Double) -> Double {
        let turn = 2 * Double.pi
        let slow: Double = 0.016 * sin(turn * 1.1 * v - time * 0.9 + ribbon * 0.9)
        let quick: Double = 0.008 * sin(turn * 2.1 * v + time * 1.3 + ribbon * 1.7)
        let voice: Double = 0.030 * ripple * sin(turn * 2.3 * v - time * 5.2 + ribbon * 0.8)
        return pow(max(sin(Double.pi * v), 0), 1.2) * (slow + quick + voice)
    }

    /// The wave's height at `v` along its length (0 to 1), as a share of its width; down is more. `edge` is 1 for the
    /// ribbon's bright edge, 0 for its soft one.
    static func height(_ v: Double, ribbon i: Int, edge: Double, time: Double, height: Double = 1, ripple: Double = 0) -> Double {
        let lean = v + 0.014 * sin(Double.pi * v) * sin(time * 0.7 + v * 4)
        let r = ribbons[i]
        let shape = edge == 1 ? r.bright(lean) : edge == 0 ? r.soft(lean) : r.soft(lean) + (r.bright(lean) - r.soft(lean)) * edge
        return height * (shape + sway(v, ribbon: Double(i), time: time, ripple: ripple))
    }

    /// The threads and points, over the ribbons.
    static func draw(_ shape: WaveShape, lit: Int?, glowing: Bool, in canvas: GraphicsContext) {
        guard shape.points.count == 7 else { return }
        let scale = max(shape.width / 360, 0.75)
        for (a, b) in threads {
            var line = Path()
            line.move(to: shape.points[a])
            line.addLine(to: shape.points[b])
            canvas.stroke(line, with: .color(Theme.wavePoint.opacity(lit == nil ? 0.88 : 0.45)), lineWidth: scale)
        }
        for (i, p) in shape.points.enumerated() {
            // The third milestone is now: always the largest.
            let normal: CGFloat = i == 2 ? 5.4 : (i < 4 ? 3.9 : 3.1)
            let radius = normal * scale * (lit == i ? 1.4 : 1)
            func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
            if glowing && (lit == nil || lit == i) {
                let halo = Gradient(colors: [Theme.waveRose.opacity(0.5), Theme.waveRose.opacity(0.16), Theme.waveRose.opacity(0)])
                canvas.fill(circle(radius * 3.4), with: .radialGradient(halo, center: p, startRadius: radius * 0.8, endRadius: radius * 3.4))
            }
            // Waiting its turn, a point is rose; lit, it's bright and larger.
            canvas.fill(circle(radius), with: .color(lit == nil || lit == i ? Theme.wavePoint : Theme.waveRose))
        }
    }
}

/// Where everything is for one frame, in points: the runs `JonasWave.metal` shades, and the seven points on them.
struct WaveShape {
    static let steps = 96
    let width: CGFloat
    /// Bright edge then soft edge of each ribbon, front ribbon first, `steps + 1` heights each.
    let curves: [Float]
    let points: [CGPoint]

    init(_ frame: WaveFrame, size: CGSize) {
        width = size.width
        let across = Double(size.width), middle = Double(size.height) / 2
        func y(_ v: Double, _ ribbon: Int, _ edge: Double) -> Double {
            middle + across * WaveDrawing.height(v, ribbon: ribbon, edge: edge, time: frame.time, height: frame.height, ripple: frame.ripple)
        }
        var runs: [Float] = []
        runs.reserveCapacity(6 * (Self.steps + 1))
        for ribbon in 0..<3 {
            for edge in [1.0, 0.0] {
                for i in 0...Self.steps { runs.append(Float(y(Double(i) / Double(Self.steps), ribbon, edge))) }
            }
        }
        curves = runs
        points = WaveDrawing.milestones.map { CGPoint(x: across * $0, y: y($0, 0, 1)) }
            + WaveDrawing.inside.map { p in
                let sway = WaveDrawing.sway(p.x, ribbon: 0.3, time: frame.time, ripple: frame.ripple)
                return CGPoint(x: across * p.x, y: middle + across * frame.height * (p.y + sway))
            }
    }
}
