import SwiftUI

// 0.76, drawings 85 and 86 (approved 2026-12-31): what Jonas did with people, the one question about someone, a job that sounds finished, and the words for a stand-up.

/// "Placed 9 people on teams", on Today for a day, with everyone and why, and Undo for each.
struct PlacedLine: View {
    let now: Date
    @EnvironmentObject private var store: MeetingStore
    @State private var open = false
    @State private var hidden = false

    var body: some View {
        let list = store.placedLately(now), placed = list.filter { $0.person != nil }, joined = list.count - placed.count
        if !list.isEmpty, !hidden {
            VStack(alignment: .leading, spacing: 6) {
                PicLabel("DONE FOR YOU")
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(placed.isEmpty ? "Joined \(joined == 1 ? "a name that was" : "\(joined) names that were") listed twice" : "Placed \(placed.count == 1 ? placed[0].title : "\(placed.count) people on teams")" + (joined > 0 ? ", and joined \(joined) listed twice" : ""))
                        .font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    WordButton(open ? "Hide" : "See") { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } }
                }
                if open {
                    ForEach(list) { d in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                Text(d.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                            }
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            if d.person != nil { WordButton("Undo") { withAnimation { store.undoDid(d) } } }
                        }
                    }
                    if joined > 0 { Text("Joined names can be taken apart in Settings, Recent changes.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                    WordButton("That\u{2019}s right") { UserDefaults.standard.set(now, forKey: "placedSeen"); withAnimation { hidden = true } }
                }
            }
            .padding(.top, 14)
        }
    }
}

/// "What does Nina Cole do for you?", only before a meeting she's coming to.
struct SomeoneNew: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("SOMEONE NEW")
            Text("What does \(name) do for you?").font(Theme.Pic.say).foregroundStyle(Theme.ink)
            Text("They\u{2019}re coming, and nobody has said.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            TextField("Runs our cloud accounts", text: $words, axis: .vertical).textFieldStyle(.plain).focused($typing).lineLimit(1...4).padding(13)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised)).accessibilityLabel("What \(name) does for you")
            FlowButtons {
                if !words.trimmingCharacters(in: .whitespaces).isEmpty { Button("Keep it") { let w = words; store.editFacts(name, "Kept what \(MeetingBrief.first(name)) does") { $0.says = String(w.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)); $0.known = nil } }.buttonStyle(SmallButtonStyle(primary: true)) }
                Button("I don\u{2019}t know") { store.editFacts(name, "Not known yet") { $0.known = .notYet } }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Doesn\u{2019}t matter") { store.editFacts(name, "Doesn\u{2019}t matter") { $0.known = .noMatter } }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }
}

/// Something of the user's that was said to be finished in a meeting: one question, and it's done everywhere or left alone.
struct SoundsFinished: View {
    let answer: HeardAnswer
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        if let id = answer.action, let (a, _) = store.openAction(id) {
            VStack(alignment: .leading, spacing: 9) {
                PicLabel("THIS SOUNDS FINISHED")
                Text(store.named(a.text)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text((answer.quote.isEmpty ? answer.answer : "\u{201C}\(answer.quote)\u{201D}") + ", \(answer.meetingTitle)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    Button("Yes, it\u{2019}s done") { withAnimation(.easeOut(duration: 0.2)) { store.heardDone(answer) }; TubeDrums.play(.done) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Wasn\u{2019}t me, or not yet") { withAnimation(.easeOut(duration: 0.2)) { store.dropAnswer(answer) } }.buttonStyle(SmallButtonStyle(primary: false))
                    WordButton("What was said", tall: true) { AskAnywhere.shared.go = .meeting(answer.meetingID) }
                }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }
}

/// The user's words for a stand-up, person by person, from the last story and what's late (drawing 86).
struct StandUpWords: View {
    let title: String
    let words: String
    let voice: VoiceTalk
    @EnvironmentObject private var store: MeetingStore
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var edited: String?

    var body: some View {
        let now = edited ?? words
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("WHAT TO SAY")
            if let e = edited {
                TextField("Your words", text: Binding(get: { e }, set: { edited = $0 }), axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.answer).padding(13)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised)).accessibilityLabel("What to say")
            } else { Text(store.named(now)).font(Theme.Pic.answer).foregroundStyle(Theme.ink).textSelection(.enabled) }
            if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            FlowButtons {
                Button("Copy it") { Platform.pasteboardString = now; Platform.announce("Copied"); notice = "Copied." }.buttonStyle(SmallButtonStyle(primary: true))
                Button("Listen") { voice.sayBrief(now) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Email it to me") { mail = OutgoingMail(to: AppSettings.workEmail.isEmpty ? [] : [AppSettings.workEmail], subject: title, body: now) }.buttonStyle(SmallButtonStyle(primary: false))
                Button(edited == nil ? "Change it" : "Start over") { edited = edited == nil ? words : nil }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 })
    }
}

/// Which meetings get words, and the words.
enum StandUp {
    static func isOne(_ title: String) -> Bool { title.lowercased().range(of: #"\b(stand[ -]?up|scrum|daily)\b"#, options: .regularExpression) != nil && title.lowercased().range(of: #"scrum of scrums|retro|planning|review"#, options: .regularExpression) == nil }

    struct Someone: Equatable { var name: String; var lines: [String] }
    /// The user first, then each person once, then what's in the way.
    static func words(you: [String], people: [Someone], blocked: [String]) -> String {
        var out: [String] = []
        if !you.isEmpty { out.append("ME\n" + you.joined(separator: "\n")) }
        out += people.filter { !$0.lines.isEmpty }.map { $0.name.uppercased() + "\n" + $0.lines.joined(separator: "\n") }
        if !blocked.isEmpty { out.append("IN THE WAY\n" + blocked.joined(separator: "\n")) }
        return out.joined(separator: "\n\n")
    }
}

@MainActor
extension MeetingStore {
    /// From the newest story and what's open now. Empty when there's nothing to say, or it isn't that kind of meeting.
    func standUpWords(_ title: String, now: Date = Date()) -> String {
        guard StandUp.isOne(title), let s = work.stories.max(by: { $0.id < $1.id }), now.timeIntervalSince(s.changedAt) < 4 * 86_400 else { return "" }
        let book = nameBook, lines = s.parts.flatMap { p in p.lines.map { (project: p.project, line: $0) } }
        func who(_ t: String) -> [String] { var seen = Set<String>(); return NameMarks.ranges(t, namePattern).compactMap { NameLinks.person(String(t[$0]), book) }.filter { seen.insert(KnowHow.plain($0)).inserted } }
        var people: [StandUp.Someone] = [], used = Set<UUID>()
        for l in lines { for n in who(l.line.text) {
            guard used.insert(l.line.id).inserted else { continue }
            if let i = people.firstIndex(where: { $0.name == n }) { people[i].lines.append(l.line.text) } else { people.append(.init(name: n, lines: [l.line.text])) }
        } }
        let mine = lines.filter { !used.contains($0.line.id) && $0.line.text.range(of: #"\b[Yy]ou(r|\u{2019}ve|\u{2019}re)?\b"#, options: .regularExpression) != nil }.map(\.line.text)
        let next = followedRows.filter { $0.item.mine == true && ($0.input.due.map { $0 < now.addingTimeInterval(86_400) } ?? false) }.prefix(3).map { "Next: \($0.item.text)" }
        let blocked = s.parts.compactMap { p in p.watch.map { "\(p.project): \($0.text)" } }
        // Said by the user, so what they did is theirs: "You sent" is "I sent".
        func mineNow(_ t: String) -> String { ToYou.asMe(t) }
        return StandUp.words(you: (mine + next).map(mineNow), people: people.map { .init(name: $0.name, lines: $0.lines.map(mineNow)) }, blocked: blocked.map(mineNow))
    }

    /// Done, as heard in a meeting: its copies too, and the question is answered. One Undo.
    func heardDone(_ a: HeardAnswer) {
        guard let id = a.action, let (item, m) = openAction(id) else { return }
        UndoCenter.shared.together("Done: \(item.text)") {
            setAction(meetingID: m.id, actionID: id, done: true)
            markAnswer(a, "yes", "Done")
        }
    }

    /// The user's open jobs a meeting could have finished: on its projects, and not from this meeting.
    func jobsToHear(_ m: Meeting) -> [(id: UUID, text: String, project: String)] {
        let on = Set(MeetingLibrary.projects(of: m).map(MeetingLibrary.key))
        return followedRows.filter { r in r.item.mine == true && r.meeting.id != m.id && r.meeting.startedAt < m.startedAt && r.item.projects(in: r.meeting).contains { on.contains(MeetingLibrary.key($0)) } }
            .prefix(8).map { ($0.id, $0.item.text, $0.item.projects(in: $0.meeting).first ?? "") }
    }
}

/// Who else someone helps and how much, and whose customer they are (0.76).
struct FactsCard: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let f = store.knowHow.facts(name), first = MeetingBrief.first(name)
        DeskCard(title: "ALSO HELPS") {
            ForEach(f?.helps ?? [], id: \.self) { h in
                HStack {
                    Text(h.words.prefix(1).uppercased() + h.words.dropFirst()).font(Theme.callout).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Remove") { store.editFacts(name, "Changed who \(first) helps") { $0.helps.removeAll { $0 == h } } }.font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44).accessibilityLabel("Remove \(h.words)")
                }
            }
            if (f?.helps ?? []).isEmpty { Text("Nobody else that I know of.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            if !store.knowHow.areas.isEmpty {
                Menu("Add a team they help") {
                    ForEach(store.knowHow.areas) { a in
                        Menu(a.name) {
                            ForEach(PersonFacts.Help.amounts, id: \.self) { m in
                                Menu(m.prefix(1).uppercased() + m.dropFirst()) {
                                    Button("On every project") { add(.init(team: a.name, much: m, project: nil)) }
                                    ForEach(store.products.map(\.name).sorted(), id: \.self) { p in Button("For \(p)") { add(.init(team: a.name, much: m, project: p)) } }
                                }
                            }
                        }
                    }
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            Menu(f?.customerOf.map { "Customer of \($0)" } ?? "Are they a customer?") {
                ForEach(store.products.map(\.name).sorted(), id: \.self) { p in Button(p) { store.editFacts(name, "\(first) is \(p)\u{2019}s customer") { $0.customerOf = p; $0.known = nil } } }
                if f?.customerOf != nil { Button("Not a customer") { store.editFacts(name, "\(first) isn\u{2019}t a customer") { $0.customerOf = nil } } }
            }
            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            if let t = f?.placedOn { Text("I put them on \(t). \(f?.placedWhy ?? "")").font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func add(_ h: PersonFacts.Help) { store.editFacts(name, "\(MeetingBrief.first(name)) helps \(h.team)") { f in f.helps.removeAll { $0.team == h.team && $0.project == h.project }; f.helps.append(h); f.known = nil } }
}

/// People from other teams who help this one.
struct TeamHelpers: View {
    let area: FunctionalArea
    let openPerson: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        let list = store.knowHow.facts.flatMap { f in f.helps.filter { Subject.key($0.team) == area.id }.map { (name: f.name, how: $0) } }
        if !list.isEmpty {
            DeskCard(title: "ALSO HELPING") {
                ForEach(Array(list.enumerated()), id: \.offset) { _, x in
                    FrontRow(title: x.name, under: [store.knowHow.area(of: x.name).first.map { "From \($0.name)" }, x.how.much, x.how.project.map { "for \($0)" }].compactMap { $0 }.joined(separator: ", "), open: { openPerson(x.name) })
                }
            }
        }
    }
}

/// What's between the user and a team, and the team's part in each project.
struct TeamAndYou: View {
    let area: FunctionalArea
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let now = Date(), who = Set(area.everyone.map(KnowHow.plain))
        let theirs = FrontLines.latestFirst(store.followedRows.filter { r in r.item.mine != true && r.item.owner.map { who.contains(KnowHow.plain(MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0)) } ?? false }) { $0.input.due }
        let owed = store.followedRows.filter { $0.item.mine == true && ($0.input.waitingOn.map { who.contains(KnowHow.plain($0)) } ?? false) }
        let on = store.teamWork(area).projects.filter { !$0.name.isEmpty }
        VStack(alignment: .leading, spacing: 0) {
            FrontSection(title: "You and \(area.name)") {
                if theirs.isEmpty, owed.isEmpty { Text("Nothing is owed either way.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8) }
                ForEach(theirs.prefix(3)) { r in
                    FrontRow(title: r.item.text, under: "\(FrontLines.short(r.item.owner ?? "")) has it. \(FrontLines.due(r.input.due, now: now))", warn: FrontLines.daysLate(r.input.due, now: now) > 0, step: store.isKnown(r.item.owner ?? "") ? "Message" : nil,
                             open: { push(.sheet(r.id)) }, act: { UndoCenter.shared.telling = store.statusTell(r) })
                }
                ForEach(owed.prefix(2)) { r in FrontRow(title: "Yours: \(r.item.text)", under: "For \(MeetingBrief.first(r.input.waitingOn ?? "")). \(FrontLines.due(r.input.due, now: now))", step: "Start", open: { push(.sheet(r.id)) }) }
            }
            if !on.isEmpty {
                FrontSection(title: "\(area.name) and your projects") {
                    ForEach(on, id: \.name) { p in
                        let dates = p.items.compactMap { ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt) }, late = dates.filter { FrontLines.daysLate($0, now: now) > 0 }.count
                        FrontRow(title: p.name, under: "\(p.items.count) open" + (late > 0 ? ", \(late) late" : dates.min().map { ", next \(Tell.lower(FrontLines.due($0, now: now)))" } ?? ""), warn: late > 0, open: { push(.productArea(p.name, area.id)) })
                    }
                }
            }
        }
    }
}

/// "Who do I go to for": a team, or something typed, and the people for it.
struct WhoForWhat: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var picked: String?

    var body: some View {
        if !store.knowHow.areas.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("WHO DO I GO TO FOR").sectionLabel().padding(.top, 8)
                FlowButtons {
                    ForEach(store.knowHow.areas) { a in Button(a.name) { withAnimation(.easeOut(duration: 0.2)) { picked = picked == a.id ? nil : a.id } }.buttonStyle(SmallButtonStyle(primary: picked == a.id, compact: true)).accessibilityAddTraits(picked == a.id ? .isSelected : []) }
                    Button("Something else") { push(.newDiscussion("Who do I go to for: ", "all")) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                }
                if let a = store.knowHow.areas.first(where: { $0.id == picked }) {
                    let list = store.knowHow.whoToAsk(a, projects: [])
                    VStack(alignment: .leading, spacing: 0) {
                        if list.isEmpty { Text("Nobody is listed for \(a.name).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        ForEach(list) { w in FrontRow(title: w.name, under: w.why, open: { push(.person(w.name)) }) }
                        WordButton("The \(a.name) team \u{203A}") { push(.area(a.id)) }
                    }
                    .glassCard()
                }
            }
        }
    }
}
