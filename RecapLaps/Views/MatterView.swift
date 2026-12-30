import SwiftUI

/// One matter, opened (0.49, drawings 34 to 37 approved 2026-12-29): what to choose and what a button does, who has to hear, what changes in Jira, how Jonas got there, and the details for the team.
struct MatterPage: View {
    let matter: Matter
    var wide = false
    /// Its title and line are already beside it (0.54).
    var bare = false
    let push: (DeskRoute) -> Void
    /// Dealt with, or put off: on to the next.
    var done: () -> Void = {}
    /// Something typed or said about it, answered in Ask.
    var ask: (String) -> Void = { _ in }
    @EnvironmentObject private var store: MeetingStore
    /// By its words, so working things through again doesn't change what was picked.
    @State private var picked: String?
    @State private var other = false
    @State private var day = Date()
    @State private var words: [String: String] = [:]
    @State private var copied: String?
    @State private var answering = false
    @State private var answer = ""
    @State private var chatting: TodayTalkView.Target?
    @State private var showTeam = false
    @State private var wronging = false
    @FocusState private var typing: Bool

    private var mark: MatterMark? { store.work.matterMark(matter.id) }
    /// Decided, whether or not everyone has heard.
    private var isSettled: Bool { ["settled", "done"].contains(mark?.state ?? "") }
    private var choice: Matter.Choice? {
        // Decided: the one with that date, or none when it was a date of the user's own.
        if isSettled, let d = mark?.date, !d.isEmpty { return matter.choices.first { $0.date == d } }
        return matter.choices.first { $0.label == picked } ?? matter.best
    }
    private var canDate: Bool { matter.choices.contains { !$0.date.isEmpty } }
    private var chosenDay: Date? { isSettled ? JiraBook.day(mark?.date ?? "") : other ? day : choice?.day }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !bare { VStack(alignment: .leading, spacing: 6) {
                if wide { Text(matter.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) } else { BigTitle(matter.title) }
                if !matter.line.isEmpty { ReadingText(matter.line, .body, color: Theme.inkSecondary) }
            } }
            // Why comes first when there's nothing to choose.
            if bare, matter.choices.isEmpty, !matter.how.isEmpty { how }
            if mark?.isStuck == true, let n = mark?.putOff.count { Text("You\u{2019}ve put this off \(n) times. Do it, give it to someone, or drop it.").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            if isSettled { settled } else if !matter.choices.isEmpty { choose } else { act }
            if !left.isEmpty { hear }
            if !edits.isEmpty, mark?.inJira != true { jira }
            if !(bare && matter.choices.isEmpty), !matter.how.isEmpty { how }
            if let s = matter.same, mark?.same[s.title] == nil { same(s) }
            team
            if wronging { SayBox(prompt: "What\u{2019}s wrong?", button: "Tell Jonas") { store.counted(.wrong); ask("About \u{201C}\(matter.title)\u{201D}: this is wrong. \($0)") } }
            FlowButtons {
                Button("Something\u{2019}s wrong") { wronging.toggle() }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                Button("Drop it") { store.drop(matter); done() }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint("Jonas won\u{2019}t bring it up again unless something new happens")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $chatting) { t in
            ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id }, start: t.start).environmentObject(store).sheetStyle()
        }
        .onAppear { if let d = matter.best?.day { day = d } }
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }

    // MARK: Choosing

    private var choose: some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel(canDate ? "CHOOSE A DATE" : matter.choices.contains { !$0.who.isEmpty } ? "CHOOSE WHO" : "WHAT I\u{2019}D CHANGE")
            // Each option has room of its own: they ran into the heading and each other (0.54).
            VStack(alignment: .leading, spacing: 6) {
            ForEach(matter.choices) { c in
                option(c.label + (c.best && matter.choices.count > 1 ? ", what I\u{2019}d do" : ""), c.why, on: !other && choice?.id == c.id) { other = false; picked = c.label }
                if c.edits.count > 0, c.date.isEmpty, c.who.isEmpty, choice?.id == c.id { NowNewList(edits: c.edits).padding(.leading, matter.choices.count > 1 ? 38 : 0) }
            }
            if canDate {
                option("Another date", "", on: other) { other = true }
                if other { DatePicker("The date", selection: $day, in: Date()..., displayedComponents: .date).font(Theme.Pic.plain).tint(Theme.accentText) }
            }
            }
            unknown
            FlowButtons {
                Button(button) { take() }.buttonStyle(SmallButtonStyle(primary: true))
                later
            }
            small(effect)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func option(_ title: String, _ under: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.inkSecondary).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 9).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var unknown: some View {
        if !matter.unknown.isEmpty {
            (Text("Not known yet: ").font(Theme.Pic.subStrong).foregroundColor(Theme.warning) + Text(matter.unknown + chance).font(Theme.Pic.plain).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Priya can tell you at 10:00."
    private var meeting: UpcomingMeeting? {
        guard !matter.askWho.isEmpty else { return nil }
        let now = Date()
        return CalendarReminders.shared.todaysMeetings(now: now).first { $0.start > now && MeetingBrief.isHere(matter.askWho, $0.attendees) }
    }
    private var chance: String {
        guard !matter.askWho.isEmpty else { return "" }
        return " " + (meeting.map { "\(MeetingBrief.first(matter.askWho)) can tell you at \($0.start.clock)." } ?? "\(MeetingBrief.first(matter.askWho)) would know.")
    }

    private var button: String {
        if let d = chosenDay { return "Use \(d.formatted(.dateTime.month(.wide).day()))" }
        guard let c = choice else { return "Do it" }
        return c.who.isEmpty ? "Add to my Jira list" : "Give it to \(MeetingBrief.first(c.who))"
    }
    /// What a tap does, said beside the button.
    private var effect: String {
        if chosenDay != nil { return "Changes \(what) in Jonas only. Nobody is told, and Jira stays the same. You can undo it." }
        if let c = choice, !c.who.isEmpty { return "\(MeetingBrief.first(c.who)) gets \(what), in Jonas only. You tell them. You can undo it." }
        return "Nothing changes in Jira until you load it. You can undo it."
    }

    /// The one thing a choice changes, by its own words.
    private var what: String {
        guard let r = (choice ?? matter.best)?.ref else { return "the date" }
        return "\u{201C}\(ProjectLine.title(r.was))\u{201D}"
    }

    @ViewBuilder private var later: some View {
        if let m = meeting, !matter.unknown.isEmpty { Button("Decide after \(m.start.clock)") { store.hide(matter, until: m.end ?? m.start.addingTimeInterval(1800)); done() }.buttonStyle(SmallButtonStyle(primary: false)) }
        else { Button("Not today") { store.putOff(matter); done() }.buttonStyle(SmallButtonStyle(primary: false)) }
    }

    private func take() {
        guard var c = choice else { return }
        if other { c = Matter.Choice(label: day.formatted(.dateTime.month(.wide).day()), date: JiraBook.dayText(day), ref: matter.choices.first { !$0.date.isEmpty }?.ref) }
        store.settle(matter, c)
        TubeDrums.play(.right)
        // Someone still has to hear about it: it stays open for that.
        if matter.tell.isEmpty { done() }
    }

    private var settled: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(Theme.icon).foregroundStyle(Theme.live).accessibilityHidden(true)
            Text(chosenDay.map { "It\u{2019}s \($0.formatted(.dateTime.month(.wide).day())) now" } ?? "Decided").font(Theme.Pic.text).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).glassCard()
    }

    // MARK: Nothing to choose

    @ViewBuilder private var act: some View {
        let r = matter.lead.flatMap { $0.kind == "action" ? $0 : nil }, item = r.flatMap { r in r.meeting.flatMap { store.meeting($0) }?.actions?.first { $0.id.uuidString == r.id } }
        VStack(alignment: .leading, spacing: 10) {
            unknown
            if answering {
                TextField("The answer", text: $answer, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).padding(.horizontal, 15).padding(.vertical, 12)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            }
            FlowButtons {
                if let r, let item, let mid = r.meeting {
                    Button("It\u{2019}s done") { store.finishAction(matter); TubeDrums.play(.done); if matter.tell.isEmpty { done() } }.buttonStyle(SmallButtonStyle(primary: left.isEmpty))
                    Button("Talk it through") { push(.sheet(item.id)) }.buttonStyle(SmallButtonStyle(primary: false))
                    if item.mine == true { Button("Help me with it") { chatting = .init(item: item, meetingID: mid, start: "Help me get this done. If it needs an email, draft it.") }.buttonStyle(SmallButtonStyle(primary: false)) }
                    else if let o = item.owner, !o.isEmpty { Button("Ask \(MeetingBrief.first(o))") { UndoCenter.shared.telling = .status(item.text, who: o, project: matter.project, due: ActionDue.date(from: item.due, meetingDate: store.meeting(mid)?.startedAt ?? Date())) }.buttonStyle(SmallButtonStyle(primary: false)) }
                } else if let q = matter.ref("question") {
                    if answering { Button("Save the answer") { store.answer(matter, q, answer); if matter.tell.isEmpty { done() } }.buttonStyle(SmallButtonStyle(primary: true)).disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                    else { Button("I know it") { answering = true; typing = true }.buttonStyle(SmallButtonStyle(primary: left.isEmpty)) }
                    if !matter.askWho.isEmpty { Button("Ask \(MeetingBrief.first(matter.askWho))") { UndoCenter.shared.telling = .question(q.id, who: matter.askWho, project: q.project) }.buttonStyle(SmallButtonStyle(primary: false)) }
                } else { Button("Dealt with") { store.finish(matter); done() }.buttonStyle(SmallButtonStyle(primary: left.isEmpty)) }
                later
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    // MARK: Who has to hear

    private var left: [Matter.Say] { DayRules.left(matter, mark ?? MatterMark(id: matter.id)) }

    private var hear: some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("WHO NEEDS TO KNOW")
            ForEach(Array(left.enumerated()), id: \.element.who) { n, s in
                if n > 0 { hair }
                Text(s.who).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                let text = Binding(get: { words[s.who] ?? Matter.words(s.words, date: chosenDay) }, set: { words[s.who] = $0 })
                TextField("What to say", text: text, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.plain).foregroundStyle(Theme.ink).padding(13)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.ground)).accessibilityLabel("Words for \(s.who), you can change them")
                FlowButtons {
                    if store.everyone.contains(where: { KnowHow.plain($0) == KnowHow.plain(s.who) }) {
                        Button("Write to \(MeetingBrief.first(s.who))") { write(s, text.wrappedValue) }.buttonStyle(SmallButtonStyle(primary: isSettled || matter.choices.isEmpty))
                        copy(s.who, text.wrappedValue)
                    } else {
                        copy(s.who, text.wrappedValue)
                        ShareLink(item: text.wrappedValue) { Text("Send") }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    Button("They know") {
                        let last = left.count == 1 && (isSettled || matter.choices.isEmpty)
                        store.toldThem(matter, s, words: text.wrappedValue)
                        if last { done() }
                    }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            small("Jonas doesn\u{2019}t send this. You do.")
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func copy(_ who: String, _ text: String) -> some View {
        Button(copied == who ? "Copied" : "Copy") { Platform.pasteboardString = text; copied = who; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
    }
    private func write(_ s: Matter.Say, _ text: String) {
        var t = Tell(who: s.who, project: matter.project, words: text, subject: matter.project.isEmpty ? matter.title : "\(matter.project): \(matter.title)")
        let m = matter, keep = store
        t.done = { keep.toldThem(m, s, words: text) }
        UndoCenter.shared.telling = t
    }

    // MARK: Jira, now and new

    /// The choice's own, else the new date on the ticket it's about.
    private var edits: [JiraFix.Edit] {
        guard !matter.choices.isEmpty else { return [] }
        if let c = choice, !c.edits.isEmpty, !other { return c.day == nil && c.who.isEmpty ? [] : c.edits }
        guard let d = chosenDay, let k = matter.ref("ticket")?.id, let i = store.jira.item(k), i.targetEnd.map({ !Calendar.current.isDate($0, inSameDayAs: d) }) ?? true else { return [] }
        return [.init(act: "set", key: k, field: JiraBook.targetEnd, to: JiraBook.dayText(d))]
    }

    private var jira: some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("IN JIRA, NOW AND NEW")
            NowNewList(edits: edits)
            FlowButtons { Button("Add to my Jira list") { store.matterInJira(matter, edits) }.buttonStyle(SmallButtonStyle(primary: false)) }
            small("Nothing changes in Jira until you load it.")
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    // MARK: How it got there

    private var how: some View {
        VStack(alignment: .leading, spacing: 0) {
            PicLabel("WHERE THIS CAME FROM").padding(.bottom, 10)
            ForEach(Array(matter.how.enumerated()), id: \.offset) { n, s in step(s, last: n == matter.how.count - 1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private func step(_ s: Matter.Step, last: Bool) -> some View {
        let sure = s.label != "NOT SURE YET", open = s.meeting.flatMap { store.meeting($0) }
        let row = HStack(alignment: .top, spacing: 13) {
            VStack(alignment: .leading, spacing: 1) {
                if !s.label.isEmpty { PicLabel(s.label) }
                Text(s.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !s.from.isEmpty { Text(s.from).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if open != nil { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).padding(.top, 14).accessibilityHidden(true) }
        }
        .padding(.leading, 27).padding(.bottom, last ? 0 : 14).frame(minHeight: 44, alignment: .top)
        .background(alignment: .topLeading) {
            ZStack(alignment: .top) {
                if !last { Rectangle().fill(Theme.line.opacity(0.3)).frame(width: 2.5).padding(.top, 8) }
                Circle().fill(sure ? Theme.link : Theme.warning).frame(width: 12, height: 12).padding(.top, 3)
            }
            .frame(width: 14).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        if let m = open { Button { push(.meeting(m.id)) } label: { row }.buttonStyle(.plain).accessibilityHint("Opens \(m.title)") } else { row }
    }

    private func same(_ s: Matter.Same) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Same thing as \u{201C}\(s.title)\u{201D}\(s.ref.kind == "ticket" ? " in Jira" : "")?").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if !s.why.isEmpty { small(s.why) }
            FlowButtons {
                Button("Yes") { store.sameThing(matter, true) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Separate") { store.sameThing(matter, false) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private var team: some View {
        let tickets = matter.refs.filter { $0.kind == "ticket" }.compactMap { store.jira.item($0.id) }
        if !matter.team.isEmpty || !tickets.isEmpty || !matter.project.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.easeOut(duration: 0.2)) { showTeam.toggle() } } label: {
                    HStack {
                        Text("Details for the team").font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: showTeam ? "chevron.up" : "chevron.down").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                    }
                    .frame(minHeight: 30).contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain).accessibilityValue(showTeam ? "Open" : "Folded")
                if showTeam {
                    ReadingDoc(matter.team.map { ReadingPart($0, .subheadline, before: 6) })
                    ForEach(tickets) { i in
                        Button { push(.jiraItem(i.key)) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(i.key), \(i.summary)").font(Theme.Pic.subStrong).foregroundStyle(Theme.link)
                                Text([i.status, i.sprint, i.targetEnd.map { "ends \(JiraReview.day($0))" }].compactMap { $0 }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !matter.project.isEmpty { Button("Open \(matter.project)") { push(.project(matter.project)) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }
}

/// A line to type, sent to Ask with what it's about.
struct SayBox: View {
    let prompt: String
    let button: String
    let send: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(prompt, text: $text, axis: .vertical).lineLimit(1...5).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).submitLabel(.send).returnSends($text, go)
                .padding(.horizontal, 15).padding(.vertical, 12).overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            Button(button, action: go).buttonStyle(SmallButtonStyle(primary: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onAppear { typing = true }
    }
    private func go() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        text = ""
        send(t)
    }
}

/// A matter as its own page on iPhone.
struct MatterRoute: View {
    let id: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    /// As it was when it was opened: a new run doesn't change it under the user.
    @State private var opened: Matter?

    var body: some View {
        ScrollView {
            Group {
                if let m = opened ?? store.dayRun?.matters.first(where: { $0.id == id }) {
                    MatterPage(matter: m, push: push, done: { dismiss() }, ask: { push(.newDiscussion($0, m.project.isEmpty ? "all" : DiscussionScope.project(m.project).raw)) })
                } else { Text("This has moved on. Go back to Today for what\u{2019}s there now.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .onAppear { if opened == nil { opened = store.dayRun?.matters.first { $0.id == id } } }
    }
}
