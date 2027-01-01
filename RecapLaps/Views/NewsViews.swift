import SwiftUI

// The pieces of how Jonas speaks (0.62, drawings 64 to 69 approved 2026-12-30): what kind of news it is, a sentence with people's names standing out, the words it wrote, and one wide button.

extension MeetingStore {
    /// Who can be named in a sentence, worked out once between changes.
    /// In a list: `once` reads a kept nil as an answer, so a plain optional would never be worked out.
    var namePattern: NSRegularExpression? { nameThem(); return once("namePattern") { [NameMarks.pattern(dayPeople, whole: GoesBy.all + dayPeople.map(GoesBy.shown).filter { $0.hasSuffix(".") })].compactMap { $0 } }.first }

    /// Shown words with the user's own name said to them: "You have the plan" (0.73). Never for words they'll send.
    func toYou(_ text: String) -> String { ToYou.say(text, names: myNames) }
    private var myNames: [String] {
        once("myNames|" + AppSettings.userName) {
            let me = PersonName.clean(AppSettings.userName)
            guard !me.isEmpty else { return [] }
            let first = MeetingBrief.firstWord(me)
            let shared = dayPeople.contains { !isMe($0) && MeetingBrief.firstWord($0).caseInsensitiveCompare(first) == .orderedSame }
            return [me, TeamName.owner(me)] + (shared ? [] : [first])
        }
    }

    /// Who goes by what, with everyone known now: a first name two people share isn't taken for one of them.
    func nameThem() { _ = once("goesBy") { GoesBy.set(people, names: dayPeople); return true } }

    var nameBook: [String: String] { nameThem(); return once("nameBook") { NameLinks.book(dayPeople.filter { !isMe($0) }) } }

    /// A sentence with people's names in the colour of something to tap: each one opens the person (0.76). A name two people share is only bold. `strong`: words that matter most, bold in ink.
    func named(_ said: String, strong: String = "") -> AttributedString {
        nameThem()
        let text = GoesBy.say(toYou(said))
        var a = AttributedString(text)
        if !strong.isEmpty, let r = a.range(of: strong) { a[r].inlinePresentationIntent = .stronglyEmphasized }
        for r in NameMarks.ranges(text, namePattern) {
            let from = text.distance(from: text.startIndex, to: r.lowerBound), n = text.distance(from: r.lowerBound, to: r.upperBound)
            let s = a.index(a.startIndex, offsetByCharacters: from), e = a.index(s, offsetByCharacters: n)
            a[s..<e].inlinePresentationIntent = .stronglyEmphasized
            if let who = NameLinks.person(String(text[r]), nameBook), let u = NameLinks.url(.person(who)) {
                a[s..<e].link = u
                a[s..<e].foregroundColor = Theme.link
            } else { a[s..<e].foregroundColor = Theme.ink }
        }
        return a
    }

    /// What kind of news a matter is, from what's known about the thing it's named for.
    func news(_ m: Matter, now: Date) -> News {
        let k = work.matterMark(m.id) ?? MatterMark(id: m.id)
        var f = News.Facts(kind: m.lead?.kind ?? "")
        f.settled = k.state == "settled"
        f.words = !DayRules.left(m, k).isEmpty
        f.choices = !m.choices.isEmpty
        f.doubt = m.isInDoubt
        f.asks = TellNews.isQuestion(m.title)
        if let r = m.lead {
            if r.kind == "action", let mt = r.meeting.flatMap({ meeting($0) }), let a = mt.actions?.first(where: { $0.id.uuidString == r.id }) {
                f.mine = a.mine == true
                f.held = f.mine || !["", "unknown", "none"].contains((a.owner ?? "").trimmingCharacters(in: .whitespaces).lowercased())
                f.due = ActionDue.date(from: a.due, meetingDate: mt.startedAt)
            } else if r.kind == "date" || r.kind == "risk", let i = project(named: r.project)?.items.first(where: { $0.id.uuidString == r.id }) {
                f.held = !(i.holder ?? "").isEmpty
                if r.kind == "date" { f.due = MilestoneOrder.rows([i]).first?.due }
            }
        }
        return News.of(f, now: now)
    }

    /// People written to about something still open, by first name: what the finish line says the user is waiting on.
    func waitingOn(_ now: Date) -> [String] {
        var seen = Set<String>()
        return liveAndAway.flatMap { work.matterMark($0.id)?.told ?? [] }.filter { !isMe($0) && $0 != "Leaders" }.map(MeetingBrief.first).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    /// Matters not finished or dropped, whether or not they're put off today.
    private var liveAndAway: [Matter] { (dayRun?.matters ?? []).filter { !["done", "dropped"].contains(work.matterMark($0.id)?.state ?? "") } }
}

extension Matter {
    /// It rests on something nobody has confirmed: the user is asked before anything is written as if it were so.
    var isInDoubt: Bool { !unknown.isEmpty || how.contains { $0.label == "NOT SURE YET" } }
}

/// The round mark and the few words over a piece of news.
struct NewsLabel: View {
    let words: String
    var mark: News.Mark = .question
    init(_ words: String, _ mark: News.Mark) { self.words = words; self.mark = mark }
    init(_ n: News) { words = n.words; mark = n.mark }
    var body: some View {
        HStack(spacing: 10) {
            NewsMark(mark: mark)
            Text(words).font(Theme.Pic.subStrong).foregroundStyle(Theme.name).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 30).accessibilityElement(children: .combine)
    }
}

struct NewsMark: View {
    let mark: News.Mark
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 27
    var body: some View {
        ZStack {
            if mark == .ready { Circle().fill(Theme.button) } else { Circle().strokeBorder(mark == .question ? Theme.link : Theme.inkSecondary, lineWidth: 2) }
            switch mark {
            case .ready: Image(systemName: "checkmark").font(Theme.caption2.weight(.heavy)).foregroundStyle(Theme.onButton)
            case .question: Image(systemName: "questionmark").font(Theme.caption2.weight(.heavy)).foregroundStyle(Theme.link)
            case .clock: Image(systemName: "clock").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.inkSecondary)
            case .open: EmptyView()
            }
        }
        .frame(width: side, height: side).accessibilityHidden(true)
    }
}

/// The words Jonas wrote, readable before anything is opened.
struct DraftWords: View {
    let words: String
    var body: some View {
        Text(words).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 17).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .textSelection(.enabled).accessibilityLabel("What I wrote: \(words)")
    }
}

/// The one step, as wide as the page.
struct WideButton: View {
    let title: String
    let go: () -> Void
    init(_ title: String, _ go: @escaping () -> Void) { self.title = title; self.go = go }
    var body: some View {
        Button(action: go) { Text(title).font(Theme.Pic.buttonWide).multilineTextAlignment(.center).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
    }
}

/// A quiet choice beside others: words only, with room to tap.
struct WordButton: View {
    let title: String
    var quiet = false
    /// As tall as a button beside it, so their words line up.
    var tall = false
    let go: () -> Void
    init(_ title: String, quiet: Bool = false, tall: Bool = false, _ go: @escaping () -> Void) { self.title = title; self.quiet = quiet; self.tall = tall; self.go = go }
    var body: some View {
        Button(action: go) {
            Text(title).font(quiet ? Theme.Pic.sub : Theme.Pic.button).foregroundStyle(quiet ? Theme.inkSecondary : Theme.link).multilineTextAlignment(.leading)
                .padding(.trailing, 14).frame(minWidth: 44, minHeight: tall ? 49 : 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// How a project stands: a shape and its word, never the colour or the shape alone (0.62).
struct LevelShape: View {
    let level: ProjectStatus.Level
    /// Something's stuck or late whatever its status says, so the sidebar never says "On track" beside a page that says it's stuck (0.73).
    var look = false
    var words = true
    static func words(_ level: ProjectStatus.Level, look: Bool) -> String { look && level != .atRisk && level != .offTrack ? ProjectStand.Mark.warn.words : level.words }
    private var mild: Bool { look && level != .atRisk && level != .offTrack }
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 11
    private var color: Color { level == .atRisk || level == .offTrack || look ? Theme.warning : Theme.inkSecondary }
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: level == .atRisk || mild ? "triangle.fill" : level == .offTrack ? "square.fill" : level == .onTrack ? "circle.fill" : "circle.dotted")
                .resizable().scaledToFit().frame(width: side, height: side).foregroundStyle(color).accessibilityHidden(true)
            if words { Text(Self.words(level, look: look)).font(Theme.Pic.sub).foregroundStyle(color).lineLimit(1) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(Self.words(level, look: look))
    }
}

/// The user's initial, at the top right: Settings and everything about them.
struct InitialButton: View {
    let go: () -> Void
    var body: some View {
        let first = AppSettings.userName.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
        Button(action: go) {
            Group { if first.isEmpty { Image(systemName: "gearshape").font(Theme.icon) } else { Text(first).font(Theme.Pic.meet) } }
                .foregroundStyle(Theme.onAccent).frame(width: 48, height: 48).background(Circle().fill(Theme.accent)).platinumRailCircle().contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel("Settings").accessibilityShowsLargeContentViewer { Label("Settings", systemImage: "gearshape") }
    }
}

/// What a meeting that just ended changed, over every project, with one yes (0.62). Anything not ticked waits for later; a tap on the words opens the whole of it.
struct EndedChanges: View {
    let meeting: Meeting
    /// Over it. Nil: that it ended.
    var label: String? = nil
    /// On the meeting's own page (0.63) there's nothing to put off, and its summary is below.
    var own = false
    /// Something given for several projects (0.64): each project under its name.
    var headed = false
    let steps: [Settle.Step]
    /// Everything about it, one project at a time.
    let look: () -> Void
    let later: () -> Void
    let summary: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var off: Set<UUID> = []

    struct Row: Identifiable { var id: UUID; var title: String; var under: String; var project: String? = nil }

    /// The lines that matter of each project, and its actions. Smaller ones wait behind the words.
    private func lines(_ s: Settle.Step) -> [ChangeLines.Line] { ChangeLines(s.others, on: s.project.flatMap { store.project(named: $0) }).first }
    private var folded: Int { steps.reduce(0) { n, s in n + ChangeLines(s.others, on: s.project.flatMap { store.project(named: $0) }).smaller.count } }
    private var rows: [Row] {
        let several = steps.compactMap(\.project).count > 1
        return steps.flatMap { s -> [Row] in
            let on = several && !headed ? s.project : nil, head = headed ? s.project ?? "Not about one project" : nil
            func under(_ t: String) -> String { [t, on].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ") }
            return lines(s).map { Row(id: $0.id, title: $0.main.text, under: under($0.main.action == .close ? "Done" : $0.main.action == .update ? was($0.main, s.project) : $0.main.action == .again ? "Said again" : "New"), project: head) }
                + s.actions.map { a in
                    let mine = a.item.mine == true, who = MeetingBrief.first(a.item.owner ?? ""), due = a.item.due ?? ""
                    return Row(id: a.id, title: a.item.text, under: under((mine ? "Yours" : who.isEmpty ? "No owner heard yet" : "\(who) has it") + (due.isEmpty ? "" : ", due \(due)")), project: head)
                }
        }
    }

    private func was(_ p: ProjectStatus.Proposal, _ project: String?) -> String {
        project.flatMap { store.project(named: $0) }?.items.first { $0.id == p.itemID }?.previousText.map { "Was \($0)" } ?? "Changed"
    }

    var body: some View {
        let all = rows, on = all.filter { !off.contains($0.id) }.count, status = steps.filter { $0.status != nil }.compactMap(\.project)
        VStack(alignment: .leading, spacing: 10) {
            NewsLabel(label ?? "\(meeting.title) ended", .ready)
            if all.isEmpty { ForEach(steps.filter { $0.status != nil }) { stands($0) } }
            else { Text("I \(meeting.given == nil ? "heard" : "found") \(all.count) \(all.count == 1 ? "change" : "changes") and wrote \(all.count == 1 ? "it" : "them") down.").font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            VStack(spacing: 0) {
                ForEach(Array(all.enumerated()), id: \.element.id) { i, r in
                    if let p = r.project, i == 0 || all[i - 1].project != p {
                        Text(p).font(Theme.Pic.question).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.top, i == 0 ? 10 : 26).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                    }
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    HStack(alignment: .top, spacing: 4) {
                        Button { if off.contains(r.id) { off.remove(r.id) } else { off.insert(r.id) } } label: { PicBox(done: !off.contains(r.id)).frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Keep: \(r.title)").accessibilityAddTraits(off.contains(r.id) ? [] : .isSelected).accessibilityHint("Not ticked, it waits for later")
                        Button(action: look) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.named(r.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                Text(store.named(r.under)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityHint("Opens what was said, and everything you can change")
                    }
                    .padding(.vertical, 8)
                }
            }
            if on > 0 { WideButton(on == 1 ? "Approve this" : "Approve these \(on)") { approve() } }
            if !all.isEmpty && !status.isEmpty || folded > 0 {
                // Asked by themselves, never swept along with the rest.
                Text([status.isEmpty || all.isEmpty ? nil : "Then I\u{2019}ll ask how \(NextStep.list(status)) \(status.count == 1 ? "stands" : "stand").", folded > 0 ? "\(folded) smaller \(folded == 1 ? "change waits" : "changes wait")." : nil].compactMap { $0 }.joined(separator: " "))
                    .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            WrapRow(gap: 6, between: 0) {
                WordButton("Look closer", look)
                if !own { WordButton("Later", later); WordButton("The whole summary", summary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func stands(_ s: Settle.Step) -> some View {
        if let p = s.status, let page = s.project.flatMap({ store.project(named: $0) }) {
            VStack(alignment: .leading, spacing: 9) {
                Text("How is \(page.name) doing?").font(Theme.Pic.say).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text(store.named("I\u{2019}d say \((p.newLevel ?? page.level).words.lowercased()). \(p.heard ?? "")")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                FlowButtons { ForEach([ProjectStatus.Level.onTrack, .atRisk, .offTrack], id: \.self) { l in Button { store.answerStatus(l, p, page); TubeDrums.play(.right) } label: { LevelShape(level: l) }.buttonStyle(SmallButtonStyle(primary: false)) } }
            }
        }
    }

    /// One Undo for all of it. What isn't ticked stays as it was, to come back to.
    private func approve() {
        let all = rows.filter { !off.contains($0.id) }.count
        UndoCenter.shared.together("\(meeting.title): \(all) approved") {
            for s in steps {
                var t = s
                t.actions = s.actions.filter { !off.contains($0.id) }
                let l = lines(s).filter { !off.contains($0.id) }
                if !l.isEmpty || !t.actions.isEmpty { store.settle(t, lines: l, dropping: []) }
            }
        }
        TubeDrums.play(.right)
        Platform.announce("\(all) approved")
    }
}
