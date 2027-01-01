import SwiftUI

// Questions one at a time (0.10): the list is only the questions; the one opened has its own page with a place for the
// answer and who to ask. Saved answers are kept with the project and used in status, briefs and Ask.

struct OpenQuestion: Identifiable, Equatable {
    var text: String
    /// The project pages whose reports need it; empty for one only suggested in a meeting.
    var projects: [String]
    /// The meeting it went unasked in, or the project's latest one.
    var meetingID: UUID?
    var area: String?
    var unasked = false
    var id: String { MeetingLibrary.key(text) }
    var group: String { projects.first ?? "Not asked in a meeting" }
}

extension MeetingStore {
    /// Every question still to answer: what reports can't say, by project, then what went unasked in the last 14 days.
    var openQuestions: [OpenQuestion] { allOpenQuestions.filter { follows($0) } }
    /// With the ones on work the user doesn't follow (0.37).
    var allOpenQuestions: [OpenQuestion] {
        var out: [OpenQuestion] = []
        for p in projects.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            for g in p.openGaps {
                if let i = out.firstIndex(where: { GapMatch.similar($0.text, g) }) { if !out[i].projects.contains(p.name) { out[i].projects.append(p.name) } }
                else { out.append(OpenQuestion(text: g, projects: [p.name], meetingID: p.lastMeetingID, area: p.gapAreas[MeetingLibrary.key(g)])) }
            }
        }
        let since = Date().addingTimeInterval(-14 * 86_400)
        for m in keptMeetings.filter({ $0.startedAt >= since }).sorted(by: { $0.startedAt > $1.startedAt }) {
            for q in MeetingTopics.unasked(m).prefix(5) where !out.contains(where: { GapMatch.similar($0.text, q) }) {
                out.append(OpenQuestion(text: q, projects: [], meetingID: m.id, unasked: true))
            }
        }
        return out
    }

    /// Answers one, on every page that asks it. One that only came up in a meeting goes on that meeting's project.
    func answerQuestion(_ q: OpenQuestion, _ state: ProjectStatus.GapState.State, _ answer: String? = nil) {
        if q.unasked, let id = q.meetingID, let m = meeting(id) {
            if state == .answered, let p = answerPage(q) { setGap(q.text, .answered, answer: answer, in: p) }
            // Hidden until later isn't kept for these; anything else settles it.
            if state != .later { markAsked(q.text, inMeeting: m.id) }
            return
        }
        for p in q.projects {
            let own = project(named: p)?.gaps.first { GapMatch.similar($0, q.text) } ?? q.text
            setGap(own, state, answer: answer, in: p)
        }
    }

    /// Who could answer it, best first; nobody listed means nobody.
    func whoCanAnswer(_ q: OpenQuestion) -> [KnowHow.Ask] {
        guard let area = knowHow.area(for: q.text, tagged: q.area) else { return [] }
        let on = q.projects.isEmpty ? answerPage(q).map { [$0] } ?? [] : q.projects
        return whoCanAnswer(q.text, in: area, on: on)
    }

    func whoCanAnswer(_ text: String, in area: FunctionalArea, on projects: [String]) -> [KnowHow.Ask] {
        let all = knowHow.whoToAsk(area, projects: projects)
        guard all.count > 1 else { return all }
        return KnowHow.canAnswer(all, text, lead: area.lead, work: workWords)
    }

    /// The words of each person's actions, done or not.
    private var workWords: [String: Set<String>] {
        once("workWords") {
            var out: [String: Set<String>] = [:]
            for m in keptMeetings { for a in m.actions ?? [] { if let o = a.owner, !o.isEmpty { out[KnowHow.plain(o), default: []].formUnion(GapMatch.words(a.text)) } } }
            return out
        }
    }

    /// Asked, and nobody has answered yet.
    func isWaiting(_ q: OpenQuestion) -> Bool {
        q.projects.contains { project(named: $0)?.gapState(q.text)?.state == .asked }
    }

    /// The few worth asking first (0.15). `today`: meetings still ahead.
    func askFirst(_ questions: [OpenQuestion], today: [UpcomingMeeting], now: Date = Date()) -> [AskFirst.Pick] {
        AskFirst.picks(questions, pages: projects, today: today, waiting: isWaiting, answers: { self.whoCanAnswer($0).map(\.name) }, now: now)
    }

    /// The page an answer is kept on, when there is one.
    func answerPage(_ q: OpenQuestion) -> String? {
        if let p = q.projects.first { return p }
        guard let m = q.meetingID.flatMap({ meeting($0) }) else { return nil }
        return MeetingLibrary.projects(of: m).compactMap { project(named: $0)?.name }.first
    }
}

/// The few to ask first, each with its reason, then the rest folded under its project (0.15). On the desk the chosen one
/// opens beside them; on iPhone it's pushed.
struct QuestionsHome: View {
    var beside = false
    /// Under Work's own title (0.31).
    var bare = false
    let discuss: (OpenQuestion) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var chosen: String?
    @State private var unfollowed = false
    @State private var going = Demo.isOn && Demo.screen == "p-question"
    @State private var showAnswers = false
    /// Going through the first few only.
    @State private var run: [String] = []
    @State private var opened: Set<String> = []
    @State private var allOf: Set<String> = []
    @State private var today: [UpcomingMeeting] = []

    private struct Fold: Identifiable {
        var id: String
        var questions: [OpenQuestion]
    }
    private static let shown = 5

    var body: some View {
        let whole = store.allOpenQuestions, followed = whole.filter { store.follows($0) }, all = unfollowed ? whole : followed
        let first = store.askFirst(all, today: today)
        let folds = self.folds(all, first)
        let list = first.map(\.question) + folds.flatMap(\.questions)
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if bare { Text(words(all.count, first.count)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) } else { deskTitle("Questions", words(all.count, first.count)) }
                    if store.follow.isOn { NotFollowed(count: unfollowed ? 0 : whole.count - followed.count, open: $unfollowed) }
                    if !first.isEmpty {
                        PicLabel("ASK THESE FIRST").padding(.top, 8)
                        ForEach(first) { p in firstRow(p, on: beside && current(list)?.id == p.id) }
                        if first.count > 1 {
                            Button("Go through these \(first.count)") { run = first.map(\.id); chosen = run.first; going = !beside }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                    }
                    if !folds.isEmpty {
                        if !first.isEmpty { PicLabel("THE REST").padding(.top, 8) }
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(folds) { f in
                                if f.id != folds.first?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                                fold(f, open: isOpen(f, folds, first), on: beside ? current(list)?.id : nil)
                            }
                        }
                        .glassCard()
                    }
                    if all.isEmpty {
                        Text("New ones show up after your next meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    let n = store.answers().count
                    if n > 0 {
                        Button { showAnswers = true } label: {
                            HStack { Text("Answered"); Spacer(); Text("\(n)") }
                                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, beside ? 28 : bare ? 18 : 20).padding(.vertical, bare ? 14 : 20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .frame(width: beside && !all.isEmpty ? 400 : nil)
            if beside, let q = current(list) {
                Rectangle().fill(Theme.hairline).frame(width: 0.5)
                ScrollView {
                    QuestionPage(q: q, pick: first.first { $0.id == q.id }, next: { next(after: q, in: list) }, discuss: { discuss(q) }, explain: { var a = q; a.text = WhyAsk.explain(q.text); discuss(a) }).id(q.id)
                        .padding(28).frame(maxWidth: 620).frame(maxWidth: .infinity)
                }
            }
        }
        .screenBackground()
        .navigationTitle("Questions")
        .inlineTitle()
        .onChange(of: list.map(\.id), initial: true) { _, _ in
            AskAnywhere.shared.shows("questions", "On screen, the first \(first.count) are the ones to ask first:\n" + list.prefix(60).enumerated().map { n, q in "\(n + 1). \(q.text)\(q.projects.isEmpty ? "" : " | " + q.projects.joined(separator: ", "))" }.joined(separator: "\n"))
        }
        .onDisappear { AskAnywhere.shared.left("questions") }
        .onAppear { today = CalendarReminders.shared.todaysMeetings().filter { $0.start > Date() } }
        .navigationDestination(isPresented: $going) { one(list, first).roomForBar() }
        .sheet(isPresented: $showAnswers) { AnswersView().environmentObject(store).sheetStyle() }
    }

    private func words(_ all: Int, _ first: Int) -> String {
        if all == 0 { return "Nothing left to answer" }
        if first == 0 { return "\(all) to answer" }
        return all == first ? "\(first) to ask first" : "\(first) to ask first. \(all - first) more can wait."
    }

    /// iPhone: one question on its own page.
    @ViewBuilder private func one(_ list: [OpenQuestion], _ first: [AskFirst.Pick]) -> some View {
        let left = run.isEmpty ? list : list.filter { run.contains($0.id) }
        ScrollView {
            if let q = left.first(where: { $0.id == chosen }) ?? left.first {
                QuestionPage(q: q, pick: first.first { $0.id == q.id }, next: { next(after: q, in: list) }, discuss: { discuss(q) }, explain: { var a = q; a.text = WhyAsk.explain(q.text); discuss(a) }).id(q.id).padding(20)
            } else {
                Text(list.isEmpty ? "All done. New questions show up after your next meeting." : "Those are done. The rest can wait.")
                    .font(Theme.callout).foregroundStyle(Theme.ink).padding(20)
            }
        }
        .screenBackground()
        .navigationTitle("\(toGo(left)) to go")
        .inlineTitle()
    }

    /// Going through the first few, one skipped counts as gone through.
    private func toGo(_ left: [OpenQuestion]) -> Int {
        guard let i = run.firstIndex(where: { $0 == chosen }) else { return left.count }
        return run[i...].filter { id in left.contains { $0.id == id } }.count
    }

    /// By project, then what's been asked, then what came up in meetings and nobody asked.
    private func folds(_ all: [OpenQuestion], _ first: [AskFirst.Pick]) -> [Fold] {
        let taken = Set(first.map(\.id))
        var asked: [OpenQuestion] = [], unasked: [OpenQuestion] = [], out: [Fold] = []
        for q in all where !taken.contains(q.id) {
            if store.isWaiting(q) { asked.append(q) }
            else if q.unasked { unasked.append(q) }
            else if let i = out.firstIndex(where: { $0.id == q.group }) { out[i].questions.append(q) }
            else { out.append(Fold(id: q.group, questions: [q])) }
        }
        if !asked.isEmpty { out.append(Fold(id: "Asked, waiting to hear", questions: asked)) }
        if !unasked.isEmpty { out.append(Fold(id: "Came up in meetings", questions: unasked)) }
        return out
    }

    /// With nothing to ask first, the first group is open so the page is never only headings.
    private func isOpen(_ f: Fold, _ folds: [Fold], _ first: [AskFirst.Pick]) -> Bool {
        first.isEmpty && f.id == folds.first?.id ? !opened.contains(f.id) : opened.contains(f.id)
    }

    private func current(_ list: [OpenQuestion]) -> OpenQuestion? { list.first { $0.id == chosen } ?? list.first }

    /// The one after it, so answering or skipping moves on by itself. Going through the first few stops at the last of them.
    private func next(after q: OpenQuestion, in list: [OpenQuestion]) {
        if let i = run.firstIndex(of: q.id) {
            if i + 1 < run.count { chosen = run[i + 1]; return }
            run = []
            if !beside { going = false; return }
        }
        guard let i = list.firstIndex(where: { $0.id == q.id }), list.count > 1 else { chosen = nil; return }
        chosen = list[(i + 1) % list.count].id
    }

    private func choose(_ q: OpenQuestion) { run = []; chosen = q.id; if !beside { going = true } }

    private func firstRow(_ p: AskFirst.Pick, on: Bool) -> some View {
        Group {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.question.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(p.reasons.first ?? "").font(p.urgent ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(p.urgent ? Theme.warning : Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let who = p.who { PersonFace(name: who) }
            }
            .glassCard()
            .overlay { if on { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, lineWidth: 2) } }
        }
        .contentShape(Rectangle())
        .onTapGesture { choose(p.question) }
        .accessibilityAction(named: "Open the question") { choose(p.question) }
        .accessibilityHint(p.who.map { "\($0) could answer it" } ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func fold(_ f: Fold, open: Bool, on: String?) -> some View {
        Button { if opened.contains(f.id) { opened.remove(f.id) } else { opened.insert(f.id) } } label: {
            HStack(spacing: 10) {
                Text(f.id).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(f.questions.count)").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
                Image(systemName: open ? "chevron.up" : "chevron.down").font(Theme.caption2.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(f.id), \(f.questions.count)")
        .accessibilityValue(open ? "Open" : "Folded")
        if open {
            let list = allOf.contains(f.id) ? f.questions : Array(f.questions.prefix(Self.shown))
            ForEach(list) { q in restRow(q, on: on == q.id) }
            if list.count < f.questions.count {
                Button("Show \(f.questions.count - list.count) more") { allOf.insert(f.id) }
                    .buttonStyle(.plain).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    .accessibilityLabel("Show \(f.questions.count - list.count) more from \(f.id)")
            }
        }
    }

    private func restRow(_ q: OpenQuestion, on: Bool) -> some View {
        Button { choose(q) } label: {
            Text(q.text).font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                .padding(.vertical, 10).padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(on ? Theme.surfaceRaised : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One question: the answer, who to ask, and nothing else in the way.
struct QuestionPage: View {
    let q: OpenQuestion
    /// Why it's among the first to ask, when it is.
    var pick: AskFirst.Pick? = nil
    let next: () -> Void
    let discuss: () -> Void
    var explain: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @State private var answer = ""
    @State private var asking: Bool?
    /// "Not mine to ask": who should, then.
    @State private var giving = false

    var body: some View {
        let meeting = q.meetingID.flatMap { store.meeting($0) }
        let page = store.answerPage(q)
        let area = store.knowHow.area(for: q.text, tagged: q.area)
        let who = store.whoCanAnswer(q).filter { !store.isMe($0.name) }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text((q.projects.isEmpty ? meeting?.title ?? "A meeting" : q.projects.joined(separator: " and ")).uppercased()).sectionLabel()
                Text(q.text).font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text(q.unasked ? "It was suggested in the meeting and nobody asked it." : "Your \(q.projects.joined(separator: " and ")) report can't say this yet.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                ForEach(pick?.reasons ?? [], id: \.self) { why in
                    Text(why + ".").font(Theme.callout.weight(.medium)).foregroundStyle(pick?.urgent == true && why == pick?.reasons.first ? Theme.warning : Theme.ink)
                }
            }
            WhyCard(q: q, explain: explain)
            if page != nil {
                DeskCard(title: "WHAT'S THE ANSWER?") {
                    TextField("Type or dictate it. Add who told you, if it helps.", text: $answer, axis: .vertical)
                        .lineLimit(3...8).font(Theme.body).padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                        .accessibilityLabel("The answer")
                    Button("Save the answer") { finish(.answered, answer) }.buttonStyle(PrimaryButtonStyle())
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Saved with today's date. Jonas uses it in this project's status, in briefs and when you ask. Leave out passwords and anything sensitive.")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            if !who.isEmpty {
                DeskCard(title: "DON'T KNOW YET? ASK") {
                    ForEach(who) { p in
                        // Each one can be asked, not only the first (0.58).
                        Button { ask(p) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(GoesBy.shown(p.name)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text(p.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer(minLength: 8)
                                Text("Ask").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.link)
                                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Theme.link)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Ask \(p.name). \(p.why)")
                        .accessibilityHint("Writes the message for you to send")
                    }
                    if let at = pick?.meeting { askAt(at, pick?.who) }
                }
            } else if let area {
                Text("This is \(area.name), and no one is listed for it.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            if q.unasked, let meeting {
                Text("Came up in \(meeting.title), \(meeting.startedAt.formatted(.dateTime.month(.abbreviated).day()))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if giving { give(who) }
            FlowButtons {
                if !giving { Button("Not mine to ask") { giving = true }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Choose who should ask it") }
                Button("Not needed") { finish(.notNeeded) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Skip for now", action: next).buttonStyle(SmallButtonStyle(primary: false))
                Menu {
                    Button("I've asked it") { finish(.asked) }
                    if !q.unasked { Button("Hide until the next meeting") { finish(.later) } }
                    Button("Discuss it", action: discuss)
                    if !q.unasked, q.projects.count == 1, let from = q.projects.first {
                        Menu("Who is it for?") {
                            if !store.knowHow.areas.isEmpty { Section("A whole team") { ForEach(store.knowHow.areas) { a in Button(a.name) { next(); store.moveQuestion(q.text, from: from, to: a.name) } } } }
                            Section("A project") { ForEach(store.products.filter { !$0.matches(from) }) { p in Button(p.name) { next(); store.moveQuestion(q.text, from: from, to: p.name) } } }
                        }
                    }
                } label: { Text("More").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finish(_ s: ProjectStatus.GapState.State, _ a: String? = nil) {
        next()
        store.answerQuestion(q, s, a)
        Platform.announce(s == .answered ? "Saved" : "Done")
    }

    /// Puts it first in that meeting's brief, or takes it back out. It stays a question until it's answered.
    @ViewBuilder private func askAt(_ m: UpcomingMeeting, _ who: String?) -> some View {
        let id = MeetingBrief.id(m.title, m.start)
        let on = asking ?? AskAt.questions(id).contains(q.text)
        let name = who.map { MeetingBrief.first($0) + " " } ?? ""
        Button(on ? "In your \(AskFirst.time(m.start)) brief" : "Ask \(name)at \(AskFirst.time(m.start))") {
            AskAt.set(q.text, id, !on)
            asking = !on
            Platform.announce(on ? "Taken out of the brief" : "Added to the brief")
        }
        .buttonStyle(SmallButtonStyle(primary: !on))
        .accessibilityHint(on ? "Takes it out of the brief for \(m.title)" : "Puts it first in the brief for \(m.title)")
    }

    /// Someone else asks it: the message is written, and once it's sent the question waits with the others that were asked.
    private func give(_ who: [KnowHow.Ask]) -> some View {
        let names = who.map(\.name), rest = store.people.map(\.name).filter { !names.contains($0) && !store.isMe($0) }.sorted()
        return DeskCard(title: "WHO SHOULD ASK IT?") {
            FlowButtons {
                ForEach(names, id: \.self) { n in Button(MeetingBrief.first(n)) { hand(to: n) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel(n) }
                if !rest.isEmpty {
                    Menu { ForEach(rest, id: \.self) { n in Button(n) { hand(to: n) } } } label: { Text("Someone else").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                }
            }
            Text("I write the message, you send it. Then it waits with the ones you\u{2019}ve asked.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            Button("Cancel") { giving = false }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
        }
    }

    private func hand(to name: String) {
        var t = Tell.yourQuestion(q.text, who: name, project: q.projects.first ?? store.answerPage(q))
        t.done = { [store, q] in store.answerQuestion(q, .asked) }
        UndoCenter.shared.telling = t
    }

    /// Teams or Mail, with the words filled in from the question itself; nothing goes to the AI.
    private func ask(_ p: KnowHow.Ask) {
        var t = Tell.question(q.text, who: p.name, project: q.projects.first ?? store.answerPage(q))
        t.done = { [store, q] in store.answerQuestion(q, .asked) }
        UndoCenter.shared.telling = t
    }
}

/// Every saved answer: find one, change it, or settle one a meeting contradicted.
struct AnswersView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var editing: String?
    @State private var text = ""

    var body: some View {
        let all = store.answers().filter { a in
            query.isEmpty || (a.gap.text + " " + (a.gap.answer ?? "") + " " + a.project).localizedCaseInsensitiveContains(query)
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Find an answer", text: $query)
                        .padding(12).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    AnswerDiffers()
                    if all.isEmpty { Text("No answer matches.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(all, id: \.gap.key) { a in
                        DeskCard(title: a.project.uppercased()) {
                            Text(a.gap.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            ReadingText(a.gap.answer ?? "")
                            HStack {
                                Text("You, \(a.gap.at.formatted(.dateTime.month(.abbreviated).day()))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                Spacer()
                                Button("Change") { text = a.gap.answer ?? ""; editing = a.project + a.gap.key }
                                    .font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                                    .accessibilityLabel("Change the answer to \(a.gap.text)")
                            }
                            if editing == a.project + a.gap.key {
                                TextField("The answer", text: $text, axis: .vertical).lineLimit(2...8)
                                    .padding(12).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                                FlowButtons {
                                    Button("Save") { store.setGap(a.gap.text, .answered, answer: text, in: a.project); editing = nil }
                                        .buttonStyle(SmallButtonStyle(primary: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    Button("Ask it again") { store.setGap(a.gap.text, nil, in: a.project); editing = nil }.buttonStyle(SmallButtonStyle(primary: false))
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle("Answered")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// A meeting said something that doesn't match a saved answer. The user decides; the answer never changes by itself.
struct AnswerDiffers: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var changing: String?
    @State private var text = ""

    var body: some View {
        ForEach(store.answersThatDiffer, id: \.said.id) { d in
            DeskCard(title: "THIS DIFFERS FROM YOUR ANSWER · \(d.answer.project.uppercased())") {
                Text("\u{201C}\(d.said.said)\u{201D}").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("\(store.meeting(d.said.meetingID)?.title ?? "A meeting"), \(d.said.date.formatted(.dateTime.month(.abbreviated).day())). "
                     + "To \u{201C}\(d.answer.gap.text)\u{201D} you saved: \(d.answer.gap.answer ?? "")")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                if changing == d.answer.gap.key {
                    TextField("The answer", text: $text, axis: .vertical).lineLimit(2...8)
                        .padding(12).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    Button("Save") { store.setGap(d.answer.gap.text, .answered, answer: text, in: d.answer.project); changing = nil }
                        .buttonStyle(SmallButtonStyle(primary: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    FlowButtons {
                        Button("Change my answer") { text = d.said.said; changing = d.answer.gap.key }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("Keep mine") { store.keepAnswer(d.answer) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
        }
    }
}
