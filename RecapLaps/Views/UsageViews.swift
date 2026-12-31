import SwiftUI

// What Jonas uses (0.67, drawing 79, approved 2026-12-30): the month in dollars and tokens, a bar for each day, what used the most, one part opened, and
// one meeting's cost. "Tell me at $25" has Today say when the month passes it.

/// The page, from Settings and from Today. iPad and Mac open a part beside the month.
struct UsagePage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var log = UsageLog.shared
    @StateObject private var voice = VoiceTalk()
    @State private var picked: UsageJob.Group?
    @State private var text = ""
    @State private var said = ""
    @FocusState private var typing: Bool

    private var now: Date { Date() }
    private var month: UsageBook { log.book.month(UsageBook.month(now)) }

    var body: some View {
        let m = month
        ScrollView {
            if wide {
                HStack(alignment: .top, spacing: 32) {
                    VStack(alignment: .leading, spacing: 0) { page(m) }.frame(maxWidth: 520, alignment: .leading)
                    if let g = picked ?? m.groups.first { VStack(alignment: .leading, spacing: 0) { UsagePart(group: g) }.frame(maxWidth: 440, alignment: .leading) }
                }
                .padding(.horizontal, 28).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 0) { page(m) }.padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bar }
        .screenBackground().navigationTitle("").inlineTitle()
    }

    @ViewBuilder private func page(_ m: UsageBook) -> some View {
        BigTitle("What Jonas uses", wide: wide)
        Text(now.formatted(.dateTime.month(.wide))).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.bottom, 12)
        if m.isEmpty {
            UsageText(log.book.isEmpty ? "**Nothing counted yet.** I count from now on, so this fills in as you use me." : "**Nothing used yet this month.**")
        } else {
            UsageText(opening(m))
            UsageBars(days: log.book.days(15, now: now)).padding(.top, 16)
            UsageHead("What used it")
            ForEach(m.groups) { g in
                let part = m.of(g)
                if wide {
                    Button { picked = g } label: { UsageLine(title: g.title, detail: Self.count(g, part), cost: part.cost, on: g == (picked ?? m.groups.first)) }.buttonStyle(.plain)
                        .accessibilityAddTraits(g == (picked ?? m.groups.first) ? .isSelected : [])
                } else {
                    NavigationLink { UsagePartPage(group: g).environmentObject(store) } label: { UsageLine(title: g.title, detail: Self.count(g, part), cost: part.cost) }.buttonStyle(.plain)
                }
            }
            Text("Worked out from Claude\u{2019}s published prices. Your bill is in your Claude account.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        }
        if let t = log.tellAt { HStack(spacing: 0) { Text("I\u{2019}ll tell you at $\(t) a month.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary); WordButton("  Don\u{2019}t") { set(nil) } }.padding(.top, 6) }
    }

    private func opening(_ m: UsageBook) -> String {
        var s = "**About \(UsageWords.money(m.cost)) this month,** \(UsageWords.tokens(m.total.tokens)) tokens."
        if let d = log.book.sinceLastMonth(now: now), let last = Calendar.current.date(byAdding: .month, value: -1, to: now) {
            let name = last.formatted(.dateTime.month(.wide))
            s += abs(d) < 500_000 ? " About the same as \(name) by this date." : " That\u{2019}s \(UsageWords.money(abs(d))) \(d > 0 ? "more" : "less") than \(name) by this date."
        } else if let f = log.book.firstDay, f > UsageBook.month(now) + "-01", let d = UsageDay.date(f) {
            s += " I\u{2019}ve counted since \(d.formatted(.dateTime.month(.wide).day()))."
        }
        return s
    }

    static func count(_ g: UsageJob.Group, _ b: UsageBook) -> String {
        let n = b.total.times
        if g == .summaries, case let k = b.meetings.count, k > 0 { return k == 1 ? "1 meeting" : "\(k) meetings" }
        if g == .ask { return n == 1 ? "1 question" : "\(n) questions" }
        return n == 1 ? "Once" : "\(n) times"
    }

    // MARK: Tell me at

    private var bar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !said.isEmpty { Text(said).font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                TextField("Tell me at $25", text: $text, prompt: Text("Tell me at $25").foregroundStyle(Theme.inkSecondary)).textFieldStyle(.plain).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                    .focused($typing).submitLabel(.send).onSubmit { take(text) }
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    TalkButton(voice: voice, terms: { [] }, send: { take($0) }, plain: true)
                } else {
                    Button { take(text) } label: { Pic(.send, 22, color: Theme.onButton).frame(width: 44, height: 44).background(Circle().fill(Theme.button)) }.buttonStyle(.plain).accessibilityLabel("Send")
                }
            }
            .padding(.leading, 18).padding(.trailing, 6).frame(minHeight: 54)
            .background(Capsule().fill(Theme.surface)).overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        }
        .padding(.horizontal, wide ? 28 : 18).padding(.vertical, 10).frame(maxWidth: wide ? 576 : .infinity, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.ground)
    }

    private func take(_ words: String) {
        guard let n = UsageWords.amount(words) else { said = "Say it with an amount, like \u{201C}Tell me at $25.\u{201D}"; return }
        text = ""; typing = false
        set(n)
        let c = month.cost
        said = c >= n * 1_000_000 ? "This month is already past $\(n)." : "I\u{2019}ll tell you on Today when a month passes $\(n). I keep working either way."
        Platform.announce(said)
    }

    private func set(_ n: Int?) {
        let was = log.tellAt
        log.tell(at: n)
        said = ""
        UndoCenter.shared.record(n.map { "Tell me at $\($0)" } ?? "Don\u{2019}t tell me") { log.tell(at: was) }
    }
}

/// One part on its own page on iPhone.
struct UsagePartPage: View {
    let group: UsageJob.Group
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) { UsagePart(group: group) }.padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading) }
            .screenBackground().navigationTitle("").inlineTitle()
    }
}

/// What one part cost this month, and why.
struct UsagePart: View {
    let group: UsageJob.Group
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var log = UsageLog.shared

    var body: some View {
        let now = Date(), b = log.book.month(UsageBook.month(now)).of(group), t = b.total
        BigTitle(group.title)
        Text(now.formatted(.dateTime.month(.wide))).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.bottom, 12)
        UsageText("**\(UsageWords.money(t.cost)) for \(t.times == 1 ? "1 time" : "\(t.times) times"),** about \(UsageWords.said(t.cost / max(1, t.times))) each.")
        UsageHead("How it adds up")
        plain("Read: \(UsageWords.tokens(t.read)) tokens", "\(what). \(UsageWords.money(t.readCost))")
        plain("Written: \(UsageWords.tokens(t.written)) tokens", "What I told you, and the thinking behind it. \(UsageWords.money(t.writtenCost))")
        if t.byItself > 0 {
            let asked = t.times - t.byItself
            plain(asked == 0 ? "All of them ran by themselves" : asked == 1 ? "You asked once" : "You asked \(asked) times", asked == 0 ? "" : "The other \(t.byItself) ran by \(t.byItself == 1 ? "itself" : "themselves")")
        }
        if t.failed > 0 { plain(t.failed == 1 ? "1 didn\u{2019}t work" : "\(t.failed) didn\u{2019}t work", "Counted here when it was paid for") }
        if group == .day { cheaper(t) }
        if group == .rest || group == .ask, b.jobs.count > 1 {
            UsageHead("What it was for")
            ForEach(b.jobs, id: \.self) { j in UsageLine(title: j.title, detail: b.of(j).total.times == 1 ? "Once" : "\(b.of(j).total.times) times", cost: b.of(j).cost, opens: false) }
        }
        let list = b.meetings.compactMap { store.meeting($0) }.prefix(12)
        if group == .briefs || group == .summaries, !list.isEmpty {
            UsageHead("By meeting")
            ForEach(Array(list)) { m in
                NavigationLink { MeetingUsagePage(id: m.id).environmentObject(store) } label: { UsageLine(title: m.title, detail: m.startedAt.formatted(.dateTime.month(.abbreviated).day()), cost: log.book.of(meeting: m.id).cost) }.buttonStyle(.plain)
            }
        }
    }

    private var what: String {
        switch group {
        case .day: return "Your projects, actions and Jira"
        case .briefs: return "What was said, and what I know about it"
        case .summaries: return "Transcripts, notes and project pages"
        case .ask: return "Your questions, and what I looked up"
        case .rest: return "What each one needed"
        }
    }

    @ViewBuilder private func cheaper(_ t: UsageRow) -> some View {
        if store.dayOnlyNew {
            UsageText("It only runs when something changed.").padding(.top, 22)
            WordButton("Run it every day anyway") { store.setSwitch("dayonlynew", false, label: "Works through the day every day") }
        } else if t.same > 0 {
            NewsLabel("Could cost less", .clock).padding(.top, 22)
            UsageText("\(t.same) of the \(t.times) ran when nothing had changed. That was about **\(UsageWords.said(t.sameCost)).**").padding(.top, 6).padding(.bottom, 12)
            WideButton("Only run when something changed") { store.setSwitch("dayonlynew", true, label: "Only runs when something changed") }
        }
    }

    private func plain(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            if !detail.isEmpty { Text(detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

/// What one meeting cost, from its menu and from the month.
struct MeetingUsagePage: View {
    let id: UUID
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var log = UsageLog.shared

    var body: some View {
        let b = log.book.of(meeting: id), m = store.meeting(id)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BigTitle(m?.title ?? "This meeting")
                if let m {
                    let mins = m.endedAt.map { Int($0.timeIntervalSince(m.startedAt) / 60) } ?? 0
                    Text(m.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + (mins > 0 ? ", \(mins) \(mins == 1 ? "minute" : "minutes")" : "")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                if b.isEmpty {
                    UsageText("**Nothing counted for this one.** Meetings are counted from the day I started, and kept for 90 days.").padding(.top, 12)
                } else {
                    UsageText("**This meeting used \(UsageWords.said(b.cost)),** \(UsageWords.tokens(b.total.tokens)) tokens.").padding(.top, 12)
                    UsageHead("What used it")
                    ForEach(b.jobs, id: \.self) { j in
                        let n = b.of(j).total.times
                        UsageLine(title: j.title, detail: n == 1 ? "Once" : "\(n) times", cost: b.of(j).cost, opens: false)
                    }
                    if let u = log.book.usualMeeting { Text("A usual meeting is about \(UsageWords.said(u)).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.top, 14) }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .onAppear { log.sampleMeeting(id) }
    }
}

/// On top of Today when the month passes the user's amount.
struct UsageTold: View {
    let amount: Int
    let see: () -> Void
    @ObservedObject private var log = UsageLog.shared

    var body: some View {
        let now = Date(), m = log.book.month(UsageBook.month(now))
        VStack(alignment: .leading, spacing: 12) {
            NewsLabel("You asked me to tell you", .clock)
            UsageText(words(m, now))
            WideButton("See what used it", see)
            HStack(spacing: 10) {
                Button("Tell me at $\(next)") { let was = log.tellAt, n = next; log.tell(at: n); UndoCenter.shared.record("Tell me at $\(n)") { log.tell(at: was) } }.buttonStyle(SmallButtonStyle(primary: false))
                Button("OK") { log.ok(amount, now) }.buttonStyle(SmallButtonStyle(primary: false))
            }
            Text("I keep working either way. The hard stop is the limit in your Claude account.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    /// The next round amount above what's used.
    private var next: Int { Self.next(amount, cost: log.book.month(UsageBook.month(Date())).cost) }
    static func next(_ amount: Int, cost: Int) -> Int { max(amount + 10, (cost / 1_000_000 / 5 + 1) * 5) }

    private func words(_ m: UsageBook, _ now: Date) -> String {
        var s = "**Jonas has used \(UsageWords.money(m.cost)) this month.**"
        if let p = log.book.pace(now: now), p > m.cost + 1_000_000 { s += " At this pace \(now.formatted(.dateTime.month(.wide))) ends near $\((p + 500_000) / 1_000_000)." }
        if let g = m.groups.first { s += " The largest part is \(g == .day ? "working through your day" : g.title.lowercased())." }
        return s
    }
}

// MARK: Pieces

/// A sentence with its point in bold.
private struct UsageText: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View {
        Text((try? AttributedString(markdown: words)) ?? AttributedString(words)).font(Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
    }
}

private struct UsageHead: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(Theme.Pic.item).foregroundStyle(Theme.ink).padding(.top, 24).padding(.bottom, 4).accessibilityAddTraits(.isHeader) }
}

private struct UsageLine: View {
    let title: String
    let detail: String
    let cost: Int
    var on = false
    var opens = true
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Pic.text).foregroundStyle(on ? Theme.link : Theme.ink)
                Text(detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Text(UsageWords.money(cost)).font(Theme.Pic.text).monospacedDigit().foregroundStyle(Theme.ink)
            if opens { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }
        }
        .padding(.vertical, 8).frame(minHeight: 44).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

enum UsageDay {
    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
}

/// The last days, today darkest.
private struct UsageBars: View {
    let days: [(date: Date, cost: Int)]
    var body: some View {
        let top = max(1, days.map(\.cost).max() ?? 1)
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(days.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).fill(Theme.link.opacity(i == days.count - 1 ? 1 : 0.35))
                        .frame(height: max(4, 92 * CGFloat(days[i].cost) / CGFloat(top))).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 96, alignment: .bottom)
            HStack {
                Text(days.first?.date.formatted(.dateTime.month(.wide).day()) ?? "")
                Spacer()
                Text("Today, \(UsageWords.money(days.last?.cost ?? 0))")
            }
            .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The last \(days.count) days")
        .accessibilityValue("Today \(UsageWords.money(days.last?.cost ?? 0)), the most in a day \(UsageWords.money(top))")
    }
}
