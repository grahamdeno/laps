#if os(iOS)
import CarPlay
import UIKit

/// The car's screen (0.29, approved 2026-12-26): it opens listening, with the Jonas wave, and offers four things to pick from. At most two of Apple's screens
/// deep. Shown only by an iPhone in a car; the app's own window need not be open.
@MainActor
final class CarScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var car: CPInterfaceController?
    private var talk: CarTalk?
    private var voice: CPVoiceControlTemplate?
    private var opened = false
    private var isRecordingScreen = false

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect controller: CPInterfaceController) {
        car = controller
        let t = CarTalk(store: AppStart.store)
        talk = t
        t.onLook = { [weak self] in self?.show($0) }
        build(recording: t.look == .busy)
    }

    /// Apple's voice screen takes at most five states, so "Off while a meeting records" is a screen of its own.
    private func build(recording: Bool) {
        guard let car, let t = talk else { return }
        let dark = car.carTraitCollection.userInterfaceStyle != .light
        let template = CPVoiceControlTemplate(voiceControlStates: CarTalk.Look.shown(recording: recording).map { state($0, dark: dark, talk: t) })
        if !recording { Self.set("trailingNavigationBarButtons", [CPBarButton(title: "More") { [weak self] _ in self?.more() }], on: template) }
        voice = template
        isRecordingScreen = recording
        car.setRootTemplate(template, animated: false) { [weak self] _, _ in self?.show(t.look) }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController controller: CPInterfaceController) {
        talk?.finished()
        talk = nil
        voice = nil
        car = nil
        opened = false
    }

    /// Opened, not just connected: now it listens.
    func sceneDidBecomeActive(_ scene: UIScene) {
        guard !opened, let talk else { return }
        opened = true
        talk.ask()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        talk?.away()
        opened = false
    }

    private func show(_ look: CarTalk.Look) {
        if (look == .busy) != isRecordingScreen { return build(recording: look == .busy) }
        guard let voice, voice.activeStateIdentifier != look.rawValue else { return }
        voice.activateVoiceControlState(withIdentifier: look.rawValue)
    }

    // MARK: Its states

    private func state(_ look: CarTalk.Look, dark: Bool, talk t: CarTalk) -> CPVoiceControlState {
        let title: String, buttons: [CPButton]
        let stop = button("Stop", "stop.fill") { $0.stop() }
        switch look {
        case .ready: title = "Tap to talk"; buttons = [button("Talk", "mic.fill") { $0.ask() }, button("Morning update", "sun.max.fill") { $0.morning() }]
        case .listening: title = "Listening"; buttons = [button("Morning update", "sun.max.fill") { $0.morning() }, button("Next meeting", "calendar") { $0.meeting() }]
        case .thinking: title = "One moment"; buttons = [stop]
        case .speaking: title = "Speaking"; buttons = [stop, button("Talk", "mic.fill") { $0.ask() }]
        case .morning: title = "Your morning"; buttons = [stop, button("Next part", "forward.fill") { $0.nextPart() }]
        case .busy: title = "Off while a meeting records"; buttons = [button("Try again", "arrow.clockwise") { $0.ask() }]
        }
        let s = CPVoiceControlState(identifier: look.rawValue, titleVariants: [title], image: CarWave.image(look, dark: dark), repeats: true)
        Self.set("actionButtons", buttons, on: s)
        return s
    }

    private func button(_ title: String, _ symbol: String, _ tap: @escaping @MainActor (CarTalk) -> Void) -> CPButton {
        let b = CPButton(image: UIImage(systemName: symbol) ?? UIImage()) { [weak self] _ in
            if let t = self?.talk { tap(t) }
        }
        b.title = title
        return b
    }

    /// Buttons on this screen came with iOS 26.4, and the SDK that builds the uploads is a little older, so they're set by name when they're there.
    private static func set(_ key: String, _ value: [Any], on object: NSObject) {
        guard !value.isEmpty, object.responds(to: NSSelectorFromString("set" + key.prefix(1).uppercased() + key.dropFirst() + ":")) else { return }
        object.setValue(value, forKey: key)
    }

    // MARK: More

    private func more() {
        talk?.stop()
        func item(_ title: String, _ symbol: String, _ tap: @escaping @MainActor (CarTalk) -> Void) -> CPGridButton {
            CPGridButton(titleVariants: [title], image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .medium)) ?? UIImage()) { [weak self] _ in
                self?.car?.popToRootTemplate(animated: true) { _, _ in }
                if let t = self?.talk { tap(t) }
            }
        }
        let grid = CPGridTemplate(title: "Jonas", gridButtons: [
            item("Morning", "sun.max") { $0.morning() },
            item("Next meeting", "calendar") { $0.meeting() },
            item("Gone quiet", "moon.zzz") { $0.quiet() },
            item("Practice", "questionmark.bubble") { $0.practice() }
        ])
        car?.pushTemplate(grid, animated: true) { _, _ in }
    }
}

/// The Jonas wave as the pictures CarPlay plays: at most 150 points square, a loop of up to 5 seconds. It can't follow the voice there, so each state has
/// its own movement, run forward then back so the loop has no seam.
@MainActor
enum CarWave {
    static let size = CGSize(width: 150, height: 58)
    static let frames = 16
    private static var made: [String: UIImage] = [:]

    static func image(_ look: CarTalk.Look, dark: Bool) -> UIImage? {
        let key = "\(look == .morning ? CarTalk.Look.speaking : look)\(dark)"
        if let have = made[key] { return have }
        let new = make(look, dark: dark)
        made[key] = new
        return new
    }

    private static func make(_ look: CarTalk.Look, dark: Bool) -> UIImage? {
        let still = look == .busy || UIAccessibility.isReduceMotionEnabled
        let half = (0..<(still ? 1 : frames)).map { picture(frame(look, Double($0) / Double(max(frames - 1, 1))), dark: dark) }
        guard half.count > 2 else { return half.first }
        return UIImage.animatedImage(with: half + half.dropFirst().dropLast().reversed(), duration: look == .thinking || look == .ready ? 4 : 2.6)
    }

    static func frame(_ look: CarTalk.Look, _ at: Double) -> WaveFrame {
        let eased = (1 - cos(at * .pi)) / 2
        switch look {
        case .ready, .busy: return WaveFrame(time: at * 2, height: 0.6)
        case .thinking: return WaveFrame(time: at * 1.6, height: 0.5, lit: WaveMotion.order[min(Int(at * Double(WaveMotion.order.count)), WaveMotion.order.count - 1)])
        case .listening: return WaveFrame(time: at * 1.3, height: 0.45 + 0.2 * eased, ripple: 0.3)
        case .speaking, .morning: return WaveFrame(time: at * 1.3, height: 0.42 + 0.26 * abs(sin(at * .pi * 2.5)), ripple: 0.6)
        }
    }

    private static func picture(_ f: WaveFrame, dark: Bool) -> UIImage {
        let look = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func color(_ c: UIColor, _ a: CGFloat) -> CGColor { c.resolvedColor(with: look).withAlphaComponent(a).cgColor }
        let rose = UIColor(Theme.waveRose), edge = UIColor(Theme.waveEdge), point = UIColor(Theme.wavePoint)
        let shape = WaveShape(f, size: size), n = WaveShape.steps + 1
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            c.setLineCap(.round); c.setLineJoin(.round)
            func at(_ run: Int, _ i: Int) -> CGPoint { CGPoint(x: size.width * CGFloat(i) / CGFloat(WaveShape.steps), y: CGFloat(shape.curves[run * n + i])) }
            for ribbon in [2, 1, 0] {
                let bright = ribbon * 2, soft = bright + 1, strength: CGFloat = ribbon == 0 ? 1 : ribbon == 1 ? 0.85 : 0.6
                let body = CGMutablePath(), line = CGMutablePath()
                body.move(to: at(bright, 0)); line.move(to: at(bright, 0))
                for i in 1..<n { body.addLine(to: at(bright, i)); line.addLine(to: at(bright, i)) }
                for i in stride(from: n - 1, through: 0, by: -1) { body.addLine(to: at(soft, i)) }
                body.closeSubpath()
                c.addPath(body); c.setFillColor(color(rose, 0.26 * strength)); c.fillPath()
                c.saveGState()
                if dark { c.setShadow(offset: .zero, blur: 9, color: color(rose, 0.8 * strength)) }
                c.addPath(line); c.setStrokeColor(color(rose, 0.7 * strength)); c.setLineWidth(3); c.strokePath()
                c.restoreGState()
                c.addPath(line); c.setStrokeColor(color(edge, 0.95 * strength)); c.setLineWidth(ribbon == 0 ? 1.8 : 1.2); c.strokePath()
            }
            for (i, p) in shape.points.enumerated() {
                let on = f.lit == nil || f.lit == i
                let r: CGFloat = (i == 2 ? 4 : i < 4 ? 3 : 2.4) * (f.lit == i ? 1.5 : 1)
                c.setFillColor(color(on ? point : rose, 1))
                c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            }
        }
    }
}
#endif
