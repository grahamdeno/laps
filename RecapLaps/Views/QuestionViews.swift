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
    var openQuestions: [OpenQuestion] {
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

    /// The page an answer is kept on, when there is one.
    func answerPage(_ q: OpenQuestion) -> String? {
        if let p = q.projects.first { return p }
        guard let m = q.meetingID.flatMap({ meeting($0) }) else { return nil }
        return MeetingLibrary.projects(of: m).compactMap { project(named: $0)?.name }.first
    }
}

/// The questions and nothing else. On the desk the chosen one opens beside them; on iPhone it's pushed.
struct QuestionsHome: View {
    var beside = false
    let discuss: (OpenQuestion) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var chosen: String?
    @State private var going = false
    @State private var showAnswers = false

    var body: some View {
        let all = store.openQuestions
        let groups = Dictionary(grouping: all, by: \.group)
        let order = all.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    deskTitle("Questions", all.isEmpty ? "Nothing left to answer" : "\(all.count) to answer")
                    ForEach(order, id: \.self) { g in
                        Text(g.uppercased()).sectionLabel().padding(.top, 8)
                        ForEach(groups[g] ?? []) { q in row(q, on: beside && current(all)?.id == q.id) }
                    }
                    if all.isEmpty {
                        Text("New ones show up after your next meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    } else if !beside {
                        Button("Go through them one at a time") { chosen = all.first?.id; going = true }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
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
                .padding(beside ? 16 : 20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .frame(width: beside && !all.isEmpty ? 340 : nil)
            if beside, let q = current(all) {
                Rectangle().fill(Theme.hairline).frame(width: 0.5)
                ScrollView {
                    QuestionPage(q: q, next: { next(after: q, in: all) }, discuss: { discuss(q) }).id(q.id)
                        .padding(28).frame(maxWidth: 620).frame(maxWidth: .infinity)
                }
            }
        }
        .screenBackground()
        .navigationTitle("Questions")
        .inlineTitle()
        .navigationDestination(isPresented: $going) {
            let left = store.openQuestions
            ScrollView {
                if let q = left.first(where: { $0.id == chosen }) ?? left.first {
                    QuestionPage(q: q, next: { next(after: q, in: left) }, discuss: { discuss(q) }).id(q.id).padding(20)
                } else {
                    Text("All done. New questions show up after your next meeting.").font(Theme.callout).foregroundStyle(Theme.ink).padding(20)
                }
            }
            .screenBackground()
            .navigationTitle(left.count == 1 ? "1 to go" : "\(left.count) to go")
            .inlineTitle()
        }
        .sheet(isPresented: $showAnswers) { AnswersView().environmentObject(store).sheetStyle() }
    }

    private func current(_ all: [OpenQuestion]) -> OpenQuestion? { all.first { $0.id == chosen } ?? all.first }

    /// The one after it, so answering or skipping moves on by itself.
    private func next(after q: OpenQuestion, in all: [OpenQuestion]) {
        guard let i = all.firstIndex(where: { $0.id == q.id }), all.count > 1 else { chosen = nil; return }
        chosen = all[(i + 1) % all.count].id
    }

    private func row(_ q: OpenQuestion, on: Bool) -> some View {
        Button { chosen = q.id; if !beside { going = true } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(q.text).font(Theme.callout.weight(.medium)).foregroundStyle(Theme.ink)
                if waiting(q) { Text("Waiting on an answer").font(Theme.caption).foregroundStyle(Theme.accentText) }
            }
            .multilineTextAlignment(.leading)
            .glassCard()
            .overlay { if on { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func waiting(_ q: OpenQuestion) -> Bool {
        q.projects.contains { store.project(named: $0)?.gapState(q.text)?.state == .asked }
    }
}

/// One question: the answer, who to ask, and nothing else in the way.
struct QuestionPage: View {
    let q: OpenQuestion
    let next: () -> Void
    let discuss: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var answer = ""
    @State private var mail: OutgoingMail?
    @State private var notice: String?

    var body: some View {
        let meeting = q.meetingID.flatMap { store.meeting($0) }
        let page = store.answerPage(q)
        let area = store.knowHow.area(for: q.text, tagged: q.area)
        let who = area.map { store.knowHow.whoToAsk($0, projects: q.projects.isEmpty ? page.map { [$0] } ?? [] : q.projects) } ?? []
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text((q.projects.isEmpty ? meeting?.title ?? "A meeting" : q.projects.joined(separator: " and ")).uppercased()).sectionLabel()
                Text(q.text).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text(q.unasked ? "It was suggested in the meeting and nobody asked it." : "Your \(q.projects.joined(separator: " and ")) report can't say this yet.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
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
            if let first = who.first {
                DeskCard(title: "DON'T KNOW YET? ASK") {
                    ForEach(who) { p in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(p.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    Button("Email \(NextStep.names([first]))") { write(to: first, meeting) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            } else if let area {
                Text("This is \(area.name), and no one is listed for it.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            if let notice { Text(notice).font(Theme.caption).foregroundStyle(Theme.ink) }
            if q.unasked, let meeting {
                Text("Came up in \(meeting.title), \(meeting.startedAt.formatted(.dateTime.month(.abbreviated).day()))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            FlowButtons {
                Button("Not needed") { finish(.notNeeded) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Skip for now", action: next).buttonStyle(SmallButtonStyle(primary: false))
                Menu {
                    Button("I've asked it") { finish(.asked) }
                    if !q.unasked { Button("Hide until the next meeting") { finish(.later) } }
                    Button("Discuss it", action: discuss)
                } label: { Text("More").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mailing($mail, notice: { notice = $0 }) { said in
            notice = said
            if said == "Sent" || said == "Opened in Mail" { store.answerQuestion(q, .asked) }
        }
    }

    private func finish(_ s: ProjectStatus.GapState.State, _ a: String? = nil) {
        next()
        store.answerQuestion(q, s, a)
        Platform.announce(s == .answered ? "Saved" : "Done")
    }

    /// Filled in from the question itself; nothing goes to the AI.
    private func write(to p: KnowHow.Ask, _ meeting: Meeting?) {
        let first = p.name.split(separator: " ").first.map(String.init) ?? p.name
        let about = q.projects.first ?? store.answerPage(q)
        mail = OutgoingMail(to: [store.knowHow.address(for: p.name)].compactMap { $0 }, subject: about.map { "Question on \($0)" } ?? "A question",
                            body: "Hi \(first),\n\n\(q.text)\n\nI'm missing this for \(about.map { "\($0)'s" } ?? "our") status. If it isn't yours to answer, could you point me to who would know?\n\nThank you")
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
                            Text(a.gap.answer ?? "").font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled)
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
