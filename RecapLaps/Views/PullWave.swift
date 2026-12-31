import SwiftUI

// Pull down on Today and let go (0.54, drawing 43, approved 2026-12-29): Jonas's wave stretches under the finger, rings like a string, and lights a dot for each step
// that's done. What's new from the other devices and the calendar is worked out here; the AI is asked only when there's something it hasn't read.

@MainActor
final class TodayRefresh: ObservableObject {
    static let shared = TodayRefresh()
    @Published private(set) var on = false
    @Published private(set) var word = ""
    /// Steps done, 0 to 3.
    @Published private(set) var lit = 0
    /// The wave has its place at the top; a long think goes on under the title.
    @Published private(set) var open = false
    private(set) var began = Date()
    private var words = BusyWords()

    func run(_ store: MeetingStore) async {
        guard !on else { return }
        on = true; lit = 0; began = Date()
        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { open = true }
        TubeDrums.play(.right)
        Platform.announce("Refreshing")
        let before = Self.known(store)
        // Each step stays long enough to be read.
        word = RefreshWords.gathering(synced: CloudSync.isOn, summary: SummaryQueue.ids.compactMap { store.meeting($0) }.first { $0.summary == nil && !$0.isDeleted }?.title)
        async let one: Void = Self.pause(1.1)
        if !Demo.isOn { store.load(); SummaryQueue.resume(store: store) }
        await one
        lit = 1
        word = RefreshWords.calendar
        async let two: Void = Self.pause(1.1)
        if !Demo.isOn { await CalendarReminders.shared.reschedule() }
        store.objectWillChange.send()
        await two
        lit = 2
        let worker = DayWorker.shared
        // Today's page is there and only meetings are new: only what they changed is read (0.75).
        if !Demo.isOn, !worker.working, store.canUpdateDay(), !store.jiraIsNewForDay, !store.meetingsForUpdate().isEmpty, ClaudeClient.current() != nil {
            word = "Reading \(store.meetingsForUpdate().last?.title ?? "the meeting")"
            await worker.updateIfReady(store, asked: true)
        } else if !Demo.isOn, worker.working || (!Features.paused && store.workReady && !store.followedPages.isEmpty && store.hasNewForDay && ClaudeClient.current() != nil) {
            // Read before it starts, so what's said is what it reads.
            let facts = store.dayFacts(), last = store.dayRun
            let fresh = facts.read.filter { id in !(last?.meetings.contains(id) ?? false) }.compactMap { store.meeting($0)?.title }
            let doing = RefreshWords.thinking(facts, meetings: fresh, jiraIsNew: store.jira.importedAt.map { $0 > last?.madeAt ?? .distantPast } ?? false, hour: Calendar.current.component(.hour, from: Date()))
            let work = Task { if !worker.working { await worker.run(store) } else { while worker.working { await Self.pause(0.5) } } }
            let turn = Task {
                var n = 0
                while !Task.isCancelled {
                    word = n < doing.count ? doing[n] : words.next()
                    n += 1
                    await Self.pause(n == doing.count ? 6 : 3)
                    // The page comes back to be read; the word stays under the title.
                    if n == 2, !Task.isCancelled { withAnimation(.easeOut(duration: 0.35)) { open = false } }
                }
            }
            await work.value
            turn.cancel()
        } else {
            word = RefreshWords.nothingNew
            await Self.pause(1)
        }
        lit = 3
        let new = Self.known(store).subtracting(before).count
        word = worker.problem != nil ? "That didn\u{2019}t finish" : RefreshWords.result(Demo.isOn ? 1 : new)
        Platform.announce(word)
        await Self.pause(1.3)
        withAnimation(.easeOut(duration: 0.35)) { open = false }
        on = false
    }

    /// Everything that could be new on Today: meetings with their summary, what's worth dealing with, and what's coming.
    private static func known(_ store: MeetingStore) -> Set<String> {
        let now = Date()
        var out = Set(store.liveMatters(now).map { "m" + $0.id })
        out.formUnion(store.keptMeetings.filter { $0.summary != nil && !$0.isOwn }.map { "k" + $0.id.uuidString })
        out.formUnion(CalendarReminders.shared.todaysMeetings(now: now).map { "c" + MeetingBrief.id($0.title, $0.start) })
        return out
    }
    private static func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
}

/// The wave as it's pulled (0 to 1), then ringing with its dots.
struct PullWave: View {
    let pull: Double
    let ringing: Bool
    let lit: Int
    let began: Date
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still || !ringing)) { ctx in
            Canvas { c, size in draw(&c, size, still ? 0 : ctx.date.timeIntervalSince(began)) }
        }
        .accessibilityHidden(true)
    }

    private func y(_ u: Double, _ k: Int, _ h: Double, _ t: Double) -> Double {
        let n = Double(k), e = sin(Double.pi * u), shape = sin(u * (8.5 + n * 1.3) + n * 1.7 + (ringing ? t * (4 + n * 0.5) : 0))
        guard ringing else { return h * 0.22 + pull * h * (0.5 * e + 0.07 * e * shape) }
        // Let go: it swings wide, then settles into a steady ripple.
        let swing = h * (0.17 + (still ? 0 : 0.24 * exp(-2.2 * max(0, t))))
        return h / 2 + swing * (1 - n * 0.2) * e * shape
    }

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = Double(size.width), h = Double(size.height)
        for k in [2, 1, 0] {
            var p = Path()
            for i in 0...80 {
                let u = Double(i) / 80, at = CGPoint(x: u * w, y: y(u, k, h, t))
                if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
            c.stroke(p, with: .color(Theme.voices[k]), style: StrokeStyle(lineWidth: 3.2 - Double(k) * 0.6, lineCap: .round))
        }
        guard ringing else { return }
        for i in 0..<3 {
            let u = 0.25 * Double(i + 1), r = i < lit ? 6.5 : 5.5
            let dot = Path(ellipseIn: CGRect(x: u * w - r, y: y(u, 0, h, t) - r, width: r * 2, height: r * 2))
            c.fill(dot, with: .color(i < lit ? Theme.ink : Theme.ground))
            c.stroke(dot, with: .color(i < lit ? Theme.ink : Theme.link), lineWidth: 1.8)
        }
    }
}

/// Tells a pull that's meant from a scroll that runs into the top (0.64): the page has to have rested there for a second first.
struct PullGate: Equatable {
    static let rest: TimeInterval = 1
    private var topSince: Date? = .distantPast
    mutating func moved(to y: CGFloat, now: Date = Date()) {
        if y > 2 { topSince = nil } else if topSince == nil { topSince = now }
    }
    func rested(now: Date = Date()) -> Bool { topSince.map { now.timeIntervalSince($0) >= Self.rest } ?? false }
}

/// Today's page, with the wave above it.
struct PullToRefresh<Page: View>: View {
    let refresh: () -> Void
    @ViewBuilder let page: Page
    @ObservedObject private var today = TodayRefresh.shared
    @State private var pulled: CGFloat = 0
    @State private var armed = false
    @State private var gate = PullGate()
    /// This pull began with the page resting at the top.
    @State private var meant = false
    private static var room: CGFloat { 118 }
    private static var enough: CGFloat { 92 }

    private var fade: Double { today.open ? 1 : Double(min(1, max(0, (pulled - 45) / 35))) }
    private var says: String { today.open ? today.word : armed ? "Let go" : "Pull" }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: today.open ? Self.room : 0)
                page
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                if today.open || meant && pulled > 6 {
                    VStack(spacing: 2) {
                        PullWave(pull: min(1, pulled / 120), ringing: today.open, lit: today.lit, began: today.began).frame(height: 80)
                        Text(says).font(Theme.Pic.text).foregroundStyle(Theme.link).lineLimit(1).minimumScaleFactor(0.7).contentTransition(.opacity)
                            .opacity(fade)
                    }
                    .padding(.horizontal, 18).frame(maxWidth: 520).frame(height: Self.room, alignment: .top)
                    // In the space the pull opens, above the page.
                    .offset(y: today.open ? 0 : -pulled)
                    .animation(.easeOut(duration: 0.2), value: today.word)
                    .accessibilityHidden(true)
                }
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { g in g.contentOffset.y + g.contentInsets.top } action: { _, y in
            gate.moved(to: y)
            let p = max(0, -y)
            pulled = p
            if !today.on, meant, !armed, p >= Self.enough { armed = true } else if armed, p < Self.enough * 0.6 { armed = false }
        }
        .onScrollPhaseChange { was, now in
            if now == .interacting, was != .interacting { meant = gate.rested() }
            // Let go while it's stretched far enough.
            guard was == .interacting, now != .interacting, armed else { return }
            armed = false
            refresh()
        }
        .sensoryFeedback(.selection, trigger: armed) { _, on in on }
        .accessibilityAction(named: "Refresh") { refresh() }
        .background {
            // iPad's keyboard and the Mac, which has no pull.
            Button("Refresh Today", action: refresh).keyboardShortcut("r", modifiers: .command).opacity(0).accessibilityHidden(true)
        }
    }
}
