import SwiftUI

// The pieces the approved picture is made of ("Jonas, the whole app", 2026-12-27; built from 0.31). Sizes come from the picture itself:
// change them there first. Every screen uses these, so a card or a row looks the same everywhere.

/// The picture's own icons, drawn as lines in a 24 point square.
enum PicIcon: String {
    case sun, wave, line, work, find, mic, people, check, warn, play, clip, send, undo, gear

    enum Fill { case none, ink, ground }

    var parts: [(String, Fill)] {
        switch self {
        case .sun: return [("M 16 12 C 16 12.7 15.82 13.39 15.46 14 C 15.11 14.61 14.61 15.11 14 15.46 C 13.39 15.82 12.7 16 12 16 C 11.3 16 10.61 15.82 10 15.46 C 9.39 15.11 8.89 14.61 8.54 14 C 8.18 13.39 8 12.7 8 12 C 8 11.3 8.18 10.61 8.54 10 C 8.89 9.39 9.39 8.89 10 8.54 C 10.61 8.18 11.3 8 12 8 C 12.7 8 13.39 8.18 14 8.54 C 14.61 8.89 15.11 9.39 15.46 10 C 15.82 10.61 16 11.3 16 12 Z", .none), ("M 12 3 L 12 5 M 12 19 L 12 21 M 3 12 L 5 12 M 19 12 L 21 12 M 5.6 5.6 L 7 7 M 17 17 L 18.4 18.4 M 5.6 18.4 L 7 17 M 17 7 L 18.4 5.6", .none)]
        case .wave: return [("M 3 12 L 5 12 M 8 8 L 8 16 M 12 5 L 12 19 M 16 8 L 16 16 M 19 12 L 21 12", .none)]
        case .line: return [("M 3 12 L 21 12", .none), ("M 10.6 12 C 10.6 12.46 10.48 12.9 10.25 13.3 C 10.02 13.7 9.7 14.02 9.3 14.25 C 8.9 14.48 8.46 14.6 8 14.6 C 7.54 14.6 7.1 14.48 6.7 14.25 C 6.3 14.02 5.98 13.7 5.75 13.3 C 5.52 12.9 5.4 12.46 5.4 12 C 5.4 11.54 5.52 11.1 5.75 10.7 C 5.98 10.3 6.3 9.98 6.7 9.75 C 7.1 9.52 7.54 9.4 8 9.4 C 8.46 9.4 8.9 9.52 9.3 9.75 C 9.7 9.98 10.02 10.3 10.25 10.7 C 10.48 11.1 10.6 11.54 10.6 12 Z", .ink), ("M 16.5 8.8 L 19.7 12 L 16.5 15.2 L 13.3 12 Z", .ground)]
        case .work: return [("M 4 7 L 5.6 8.6 L 8.5 5.5 M 4 16 L 5.6 17.6 L 8.5 14.5 M 12 7 L 20 7 M 12 16.5 L 20 16.5", .none)]
        case .find: return [("M 17 11 C 17 12.05 16.72 13.09 16.2 14 C 15.67 14.91 14.91 15.67 14 16.2 C 13.09 16.72 12.05 17 11 17 C 9.95 17 8.91 16.72 8 16.2 C 7.09 15.67 6.33 14.91 5.8 14 C 5.28 13.09 5 12.05 5 11 C 5 9.95 5.28 8.91 5.8 8 C 6.33 7.09 7.09 6.33 8 5.8 C 8.91 5.28 9.95 5 11 5 C 12.05 5 13.09 5.28 14 5.8 C 14.91 6.33 15.67 7.09 16.2 8 C 16.72 8.91 17 9.95 17 11 Z", .none), ("M 15.5 15.5 L 20 20", .none)]
        case .mic: return [("M 12 4 L 12 4 C 12.53 4 13.04 4.14 13.5 4.4 C 13.96 4.67 14.33 5.04 14.6 5.5 C 14.86 5.96 15 6.47 15 7 L 15 11 C 15 11.53 14.86 12.04 14.6 12.5 C 14.33 12.96 13.96 13.33 13.5 13.6 C 13.04 13.86 12.53 14 12 14 L 12 14 C 11.47 14 10.96 13.86 10.5 13.6 C 10.04 13.33 9.67 12.96 9.4 12.5 C 9.14 12.04 9 11.53 9 11 L 9 7 C 9 6.47 9.14 5.96 9.4 5.5 C 9.67 5.04 10.04 4.67 10.5 4.4 C 10.96 4.14 11.47 4 12 4 Z", .none), ("M 6 12 C 6 13.27 6.4 14.5 7.15 15.53 C 7.89 16.55 8.94 17.31 10.15 17.71 C 11.35 18.1 12.65 18.1 13.85 17.71 C 15.06 17.31 16.11 16.55 16.85 15.53 C 17.6 14.5 18 13.27 18 12 M 12 18 L 12 21", .none)]
        case .people: return [("M 12 9 C 12 9.53 11.86 10.04 11.6 10.5 C 11.33 10.96 10.96 11.33 10.5 11.6 C 10.04 11.86 9.53 12 9 12 C 8.47 12 7.96 11.86 7.5 11.6 C 7.04 11.33 6.67 10.96 6.4 10.5 C 6.14 10.04 6 9.53 6 9 C 6 8.47 6.14 7.96 6.4 7.5 C 6.67 7.04 7.04 6.67 7.5 6.4 C 7.96 6.14 8.47 6 9 6 C 9.53 6 10.04 6.14 10.5 6.4 C 10.96 6.67 11.33 7.04 11.6 7.5 C 11.86 7.96 12 8.47 12 9 Z", .none), ("M 3.5 19 C 4.1 15.6 6.3 14 9 14 C 11.7 14 13.9 15.6 14.5 19 M 16 7 C 16.52 7.21 16.97 7.57 17.28 8.03 C 17.59 8.49 17.76 9.04 17.76 9.6 C 17.76 10.16 17.59 10.71 17.28 11.17 C 16.97 11.63 16.52 11.99 16 12.2 M 17.5 14.5 C 19.2 15.2 20.2 16.7 20.5 19", .none)]
        case .check: return [("M 5 12.5 L 9.5 17 L 19 7.5", .none)]
        case .warn: return [("M 12 4 L 21 20 L 3 20 Z", .none), ("M 12 10 L 12 14.5 M 12 17.3 L 12 17.5", .none)]
        case .play: return [("M 8 5 L 19 12 L 8 19 Z", .ink)]
        case .clip: return [("M 8 12.5 L 14 6.5 C 14.46 6.15 15.01 5.95 15.58 5.91 C 16.16 5.87 16.73 5.99 17.24 6.27 C 17.74 6.54 18.16 6.96 18.43 7.46 C 18.71 7.97 18.83 8.54 18.79 9.12 C 18.75 9.69 18.55 10.24 18.2 10.7 L 10.2 18.7 C 9.43 19.28 8.52 19.62 7.56 19.69 C 6.6 19.76 5.65 19.55 4.8 19.09 C 3.96 18.63 3.27 17.94 2.81 17.1 C 2.35 16.25 2.14 15.3 2.21 14.34 C 2.28 13.38 2.62 12.47 3.2 11.7 L 10.7 4.2", .none)]
        case .send: return [("M 12 19 L 12 5 M 6 11 L 12 5 L 18 11", .none)]
        case .undo: return [("M 9 7 L 4.5 11.5 L 9 16 M 5 11.5 L 14 11.5 C 15.06 11.5 16.08 11.83 16.94 12.45 C 17.79 13.08 18.43 13.95 18.76 14.95 C 19.08 15.96 19.08 17.04 18.76 18.05 C 18.43 19.05 17.79 19.92 16.94 20.55 C 16.08 21.17 15.06 21.5 14 21.5 L 12 21.5", .none)]
        case .gear: return [("M 15 12 C 15 12.53 14.86 13.04 14.6 13.5 C 14.33 13.96 13.96 14.33 13.5 14.6 C 13.04 14.86 12.53 15 12 15 C 11.47 15 10.96 14.86 10.5 14.6 C 10.04 14.33 9.67 13.96 9.4 13.5 C 9.14 13.04 9 12.53 9 12 C 9 11.47 9.14 10.96 9.4 10.5 C 9.67 10.04 10.04 9.67 10.5 9.4 C 10.96 9.14 11.47 9 12 9 C 12.53 9 13.04 9.14 13.5 9.4 C 13.96 9.67 14.33 10.04 14.6 10.5 C 14.86 10.96 15 11.47 15 12 Z", .none), ("M 12 3.5 L 12 6.5 M 12 17.5 L 12 20.5 M 3.5 12 L 6.5 12 M 17.5 12 L 20.5 12 M 6 6 L 8.1 8.1 M 15.9 15.9 L 18 18 M 6 18 L 8.1 15.9 M 15.9 8.1 L 18 6", .none)]
        }
    }
}

struct Pic: View {
    let icon: PicIcon
    var size: CGFloat = 22
    var weight: CGFloat = 2
    var color: Color = Theme.ink
    init(_ icon: PicIcon, _ size: CGFloat = 22, weight: CGFloat = 2, color: Color = Theme.ink) {
        self.icon = icon; self.size = size; self.weight = weight; self.color = color
    }

    var body: some View {
        ZStack {
            ForEach(Array(icon.parts.enumerated()), id: \.offset) { _, p in
                let shape = PicShape(words: p.0)
                if p.1 != .none { shape.fill(p.1 == .ink ? color : Theme.surface) }
                shape.stroke(color, style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// M, L, C and Z with plain numbers, in a 24 point square.
struct PicShape: Shape {
    let words: String
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let k: CGFloat = rect.width / 24
        var it = words.split(separator: " ").makeIterator()
        func point() -> CGPoint {
            let x = CGFloat(Double(it.next() ?? "0") ?? 0), y = CGFloat(Double(it.next() ?? "0") ?? 0)
            return CGPoint(x: rect.minX + x * k, y: rect.minY + y * k)
        }
        while let w = it.next() {
            switch w {
            case "M": p.move(to: point())
            case "L": p.addLine(to: point())
            case "C": let a = point(), b = point(), c = point(); p.addCurve(to: c, control1: a, control2: b)
            case "Z": p.closeSubpath()
            default: break
            }
        }
        return p
    }
}

extension View {
    /// The picture sets its big words close together. Older systems keep the font's own line height.
    @ViewBuilder func tight(_ factor: CGFloat) -> some View {
        if #available(iOS 26, macOS 26, *) { lineHeight(.multiple(factor: factor)).textRenderer(WholeLetters()) } else { self }
    }
}

/// Lines set close together keep the tails of their letters: without the room below, the "g" and "y" of the last line are cut off.
struct WholeLetters: TextRenderer {
    var displayPadding: EdgeInsets { EdgeInsets(top: 6, leading: 2, bottom: 12, trailing: 2) }
    func draw(layout: Text.Layout, in context: inout GraphicsContext) { for line in layout { context.draw(line) } }
}

/// The one big line at the top of a page.
struct BigTitle: View {
    let text: String
    var wide = false
    init(_ text: String, wide: Bool = false) { self.text = text; self.wide = wide }
    var body: some View {
        Text(text).font(wide ? Theme.Pic.bigWide : Theme.Pic.big).tracking(wide ? -0.54 : -0.47).tight(1.12)
            .foregroundStyle(Theme.ink)
            // One word ("Thursday") gets smaller rather than breaking in two (0.68).
            .lineLimit(text.contains(" ") ? nil : 1).minimumScaleFactor(text.contains(" ") ? 1 : 0.6).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

/// "ASK", "NEXT": what a card holds.
struct PicLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Theme.Pic.label).tracking(0.26).foregroundStyle(Theme.inkSecondary) }
}

/// A line in a card: what it is, a few words under it, and something at the end. `first` leaves out the thin line above it.
struct PicRow<Mark: View, End: View>: View {
    let title: String
    var detail: String = ""
    var warn = false
    var first = true
    @ViewBuilder var mark: Mark
    @ViewBuilder var end: End

    var body: some View {
        VStack(spacing: 0) {
            if !first { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 9) }
            HStack(spacing: 12) {
                mark
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if !detail.isEmpty { Text(detail).font(warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                end
            }
            .frame(minHeight: 46)
        }
    }
}
extension PicRow where Mark == EmptyView, End == EmptyView {
    init(_ title: String, _ detail: String = "", warn: Bool = false, first: Bool = true) {
        self.init(title: title, detail: detail, warn: warn, first: first, mark: { EmptyView() }, end: { EmptyView() })
    }
}

/// A person's initials, or a dashed question mark when nobody has it.
private struct OpenPersonKey: EnvironmentKey { static let defaultValue: (@MainActor (String) -> Void)? = nil }
extension EnvironmentValues {
    /// Opens a person's page from wherever their circle is (0.31). Nil in a sheet, where the page would open behind it.
    var openPerson: (@MainActor (String) -> Void)? {
        get { self[OpenPersonKey.self] }
        set { self[OpenPersonKey.self] = newValue }
    }
}

/// Someone's circle that opens their page (his yes, 2026-12-27: you want the person where the work is, not a list of people).
struct PersonFace: View {
    let name: String?
    @Environment(\.openPerson) private var openPerson

    var body: some View {
        if let name, name != "Me", let openPerson {
            Button { openPerson(name) } label: { PicFace(name: name).padding(6).contentShape(Rectangle()) }
                .buttonStyle(.plain).padding(-6)
                .accessibilityLabel(name).accessibilityHint("Opens their page")
        } else { PicFace(name: name) }
    }
}

struct PicFace: View {
    let name: String?
    var large = false
    /// Alone at the top of their page.
    var huge = false
    static func initials(_ name: String) -> String {
        let p = name.split(separator: " ").filter { $0.first?.isLetter == true }
        guard let f = p.first?.first else { return "?" }
        return (String(f) + (p.count > 1 ? String(p[p.count - 1].prefix(1)) : "")).uppercased()
    }
    var body: some View {
        let side: CGFloat = huge ? 96 : large ? 62 : 38
        Group {
            if let name {
                Text(name == "Me" ? "Me" : Self.initials(GoesBy.shown(name))).foregroundStyle(Theme.onButton).frame(width: side, height: side).background(Circle().fill(Theme.button))
            } else {
                Text("?").foregroundStyle(Theme.warning).frame(width: side, height: side)
                    .background(Circle().strokeBorder(Theme.warning, style: StrokeStyle(lineWidth: 2, dash: [4, 4])))
            }
        }
        .font(huge ? Theme.Pic.big : large ? Theme.Pic.question : Theme.Pic.face)
        .photo(of: name, side: side)
        .accessibilityLabel(name ?? "No owner heard yet")
    }
}

/// An empty box to tick.
struct PicBox: View {
    var done = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).strokeBorder(done ? Theme.link : Theme.inkFaint, lineWidth: 2)
            if done { Pic(.check, 18, weight: 3, color: Theme.link) }
        }
        .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }
}

/// The round mark for "nothing left".
struct PicTick: View {
    var body: some View { Pic(.check, 46, weight: 3, color: Theme.onAccent).frame(width: 86, height: 86).background(Circle().fill(Theme.accent)) }
}

/// Record: a ring around a dot, on every page.
struct RecordRound: View {
    var size: CGFloat = 54
    var body: some View {
        ZStack {
            Circle().fill(Theme.accent)
            Circle().fill(Theme.onAccent).padding(size * 5 / 54)
            Circle().fill(Theme.accent).padding(size * 9 / 54)
        }
        .overlay(Circle().strokeBorder(Theme.rail, lineWidth: 1))
        .frame(width: size, height: size)
    }
}

/// "Ask or find", on every page. The words open it. Hold the microphone to talk and let go to send (0.37); a quick tap opens it listening, so holding is never needed.
struct AskField: View {
    let text: String
    var small = false
    /// The + that gives Jonas an email, photo or file (0.52), about this page.
    var gives: AskAbout? = nil
    let open: () -> Void
    let talk: () -> Void
    /// What was said while the microphone was held. Nil: a hold does the same as a tap.
    var say: ((String) -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @StateObject private var ear = VoiceTalk()
    @GestureState private var pressed = false
    @State private var slidUp = false
    @State private var strayed = false
    @State private var down: Date?

    private var hearing: Bool { ear.isHearing || ear.phase == .finishing }
    private var line: String {
        if hearing { return slidUp ? "Let go to cancel" : ear.words.isEmpty ? "Listening. Let go to send" : ear.words }
        return ear.problem ?? text
    }

    var body: some View {
        HStack(spacing: 0) {
            if let gives, !hearing { GivePlus(about: gives, attach: { AskAnywhere.shared.attaching($0, store, about: gives) }, talk: talk).padding(.leading, 4) }
            // No microphone in the box (0.82, drawing 103): a tap types, a hold talks, and the + menu has it too.
            HStack(spacing: 10) {
                if hearing { TalkWave(voice: ear) } else if gives == nil { Pic(.find, 20, color: Theme.inkSecondary) }
                if !hearing || ear.phase == .finishing || slidUp { Text(line).font(Theme.Pic.plain).foregroundStyle(hearing ? Theme.onAccent : Theme.inkSecondary).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(.leading, gives == nil || hearing ? 18 : 6).padding(.trailing, 16).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, now, _ in now = true }.onChanged { slidUp = $0.translation.height < -80 || $0.translation.height > 80; if abs($0.translation.height) > 16 || abs($0.translation.width) > 24 { strayed = true } })
            .onChange(of: pressed) { _, on in if on { press() } else { release() } }
            .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel(text).accessibilityHint("Opens a conversation")
            .accessibilityAction { open() }.accessibilityAction(named: "Talk to Jonas") { talk() }
            .help("Tap to type. Hold to talk, let go to send")
        }
        .frame(height: small ? 46 : 54)
        .background { if hearing { Capsule().fill(Theme.accent) } }
        .floating(Capsule())
        .overlay(alignment: .top) { if hearing { TalkHint(slidUp: slidUp).offset(y: -30) } }
        .animation(.easeOut(duration: 0.15), value: hearing)
    }

    /// A quarter of a second tells a hold from a tap, which opens the conversation as before.
    private func press() {
        let at = Date()
        down = at
        slidUp = false
        strayed = false
        guard say != nil else { return }
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard down == at else { return }
            await ear.begin(terms: store.projects.map(\.name) + store.people.map(\.name) + store.glossary.map(\.term))
        }
    }

    private func release() {
        guard let at = down else { return }
        down = nil
        // A finger that was on its way somewhere else doesn't open anything.
        if say == nil || Date().timeIntervalSince(at) < 0.25 { if !strayed { open() }; return }
        if slidUp { slidUp = false; ear.cancel(); return }
        // After `begin` has started.
        Task { if let said = await ear.end() { say?(said) } }
    }
}

/// A row of choices, the picked one raised.
struct PicSegments: View {
    let choices: [String]
    @Binding var picked: String
    var wide = false
    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { c in
                Button { withAnimation(.easeOut(duration: 0.15)) { picked = c } } label: {
                    Text(c).font(wide ? Theme.Pic.text : Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background { if c == picked { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.surface) } }
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain).accessibilityAddTraits(c == picked ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.track))
        .frame(maxWidth: wide ? 620 : .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// A project in one row: its name, and its line without words. Two meetings back, now, and the next date.
struct MiniLine: View {
    let name: String
    let level: ProjectStatus.Level
    let line: ProjectLine
    /// Its place in the user's order (0.35).
    var place: Int? = nil

    private var late: Bool { level == .atRisk || level == .offTrack || line.ahead.contains(where: \.late) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                PlaceNumber(place: place)
                LevelMark(level: level, size: 18, late: late)
                Text(name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            }
            Canvas { c, size in
                let w = size.width, y: CGFloat = 20
                let start: CGFloat = 10, second: CGFloat = w * 0.25, now: CGFloat = w * 0.5, next: CGFloat = w * 0.8
                func stroke(_ a: CGFloat, _ b: CGFloat, _ color: Color, _ style: StrokeStyle) {
                    var p = Path(); p.move(to: CGPoint(x: a, y: y)); p.addLine(to: CGPoint(x: b, y: y)); c.stroke(p, with: .color(color), style: style)
                }
                func dot(_ x: CGFloat, _ r: CGFloat, _ color: Color) { c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color)) }
                stroke(start - 2, now, Theme.line, StrokeStyle(lineWidth: 5, lineCap: .round))
                stroke(now, w - 8, Theme.inkFaint, StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 9]))
                if line.past.count > 1 { dot(start, 8, Theme.line) }
                if !line.past.isEmpty { dot(second, 8, Theme.line) }
                dot(now, 19, Theme.line.opacity(0.2))
                dot(now, 10, Theme.line)
                if !line.ahead.isEmpty {
                    var d = Path()
                    d.move(to: CGPoint(x: next, y: y - 12)); d.addLine(to: CGPoint(x: next + 12, y: y)); d.addLine(to: CGPoint(x: next, y: y + 12)); d.addLine(to: CGPoint(x: next - 12, y: y)); d.closeSubpath()
                    c.fill(d, with: .color(Theme.surface))
                    c.stroke(d, with: .color(late ? Theme.warning : Theme.line), lineWidth: 3.5)
                }
            }
            .frame(height: 40)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(level.words)" + (line.ahead.first.map { ". \($0.late ? "Was due" : "Next:") \($0.text), \($0.date.formatted(.dateTime.month(.wide).day()))" } ?? ""))
    }
}

/// The live line of what's heard, on plum, while the box is held.
struct TalkWave: View {
    @ObservedObject var voice: VoiceTalk
    @State private var heights: [CGFloat] = Array(repeating: 0.15, count: 22)
    private let beat = Timer.publish(every: 0.07, on: .main, in: .common).autoconnect()
    var body: some View {
        HStack(spacing: 4) {
            ForEach(heights.indices, id: \.self) { i in Capsule().fill(Theme.onAccent).frame(width: 4, height: 6 + 26 * heights[i]) }
        }
        .frame(maxWidth: .infinity).animation(.linear(duration: 0.07), value: heights)
        .onReceive(beat) { _ in heights.removeFirst(); heights.append(min(1, max(0.05, CGFloat(voice.loudness)))) }
        .accessibilityLabel("Listening")
    }
}

struct TalkHint: View {
    let slidUp: Bool
    var body: some View {
        Text(slidUp ? "Let go to cancel" : "Let go to send. Slide up to cancel").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            .padding(.horizontal, 12).padding(.vertical, 3).background(Capsule().fill(Theme.ground)).fixedSize()
    }
}
