import SwiftUI

extension MeetingStore {
    /// An update goes to other people, so the user's own work is under their name when it's set in Settings.
    var updateName: String { let n = AppSettings.userName.trimmingCharacters(in: .whitespaces); return n.isEmpty ? "You" : n }

    /// Actions for the morning and evening updates: open ones in their order, and those done since `from` on this device.
    func updateActions(since from: Date) -> [DailyUpdate.Action] {
        let r = RankedActions(store: self, mineOnly: false)
        let done = DoneLog.since(from)
        func make(_ a: ActionItem, _ m: Meeting) -> DailyUpdate.Action {
            var who = OwnerNames.read(a.owner, knowHow: knowHow, me: updateName)
            if a.mine == true, !who.people.contains(updateName) { who.people.insert(updateName, at: 0) }
            return DailyUpdate.Action(text: a.text, owner: a.mine == true ? updateName : (a.owner ?? "").trimmingCharacters(in: .whitespaces),
                                      due: ActionDue.date(from: a.due, meetingDate: m.startedAt), done: a.done, projects: a.projects(in: m),
                                      people: who.people, group: who.group, team: team(of: a, who), doneAt: a.doneAt)
        }
        let finished = keptMeetings.flatMap { m in (m.actions ?? []).filter { $0.done && ($0.doneAt.map { $0 >= from } ?? done.contains($0.id)) && follows($0, in: m) }.map { make($0, m) } }
        return finished + r.list.compactMap { r.rows[$0] }.filter { follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }.map { make($0.item, $0.meeting) }
    }

    /// The update as it's on screen, for Ask (0.27), with everyone as first name and last initial.
    func updateForTheAI(when: String, by: String, team: String) -> String {
        let kind: DailyUpdate.Kind = when == "morning" ? .morning : when == "weekly" ? .weekly : when == "two weeks" ? .twoWeeks : .evening
        let area = team.isEmpty ? nil : knowHow.area(named: team)
        if !team.isEmpty, area == nil { return "There's no team called \(team)." }
        let all = updateActions(since: DailyUpdate.start(kind, now: Date()))
        let parts: [DailyUpdate.Part]
        switch by {
        case "team": parts = DailyUpdate.byTeam(all, teams: knowHow.areas)
        case "person": parts = DailyUpdate.byPerson(kind, actions: all, me: updateName, team: area?.id, home: { n in self.knowHow.area(of: n).map(\.name) })
        default: parts = DailyUpdate.byProject(kind, pages: projects, actions: all, team: area?.id)
        }
        var out = DailyUpdate.text(kind, parts: parts, filter: area?.name)
        var names = Set(everyone + all.flatMap(\.who))
        for p in projects { for i in p.items { if let o = i.roamOwner { names.insert(o) } } }
        // The longest first, so "Dana Reyes" isn't cut by "Dana".
        for n in names.sorted(by: { $0.count > $1.count }) where n.contains(" ") { out = out.replacingOccurrences(of: n, with: TeamName.owner(n)) }
        return out
    }

    /// The team whose work an action is: where it was put, what its words name, the team it was given to, else the one team its people are in.
    private func team(of a: ActionItem, _ who: OwnerNames.Who) -> String? {
        if let t = ProductWork.areaName(a.text, tagged: a.area, components: [], knowHow: knowHow) { return t }
        if let g = who.group {
            let k = Subject.key(g)
            if let t = knowHow.area(for: g, tagged: g) ?? knowHow.areas.first(where: { k.count >= 4 && $0.id.hasPrefix(k) }) { return t.name }
        }
        let homes = Set(who.people.flatMap { knowHow.area(of: $0).map(\.name) })
        return homes.count == 1 ? homes.first : nil
    }

    /// Names that may be one person, and people in no team, from open work.
    func namesToCheck(settled: Set<String>) -> [OwnerNames.Check] {
        let work = keptMeetings.flatMap { $0.actions ?? [] }.filter { !$0.done && !$0.isDismissed && !$0.isMaybe && $0.mine != true }.map { a -> (people: [String], team: String?) in
            let who = OwnerNames.read(a.owner, knowHow: knowHow, me: updateName)
            return (who.people, ProductWork.areaName(a.text, tagged: a.area, components: [], knowHow: knowHow))
        }
        // One answer for a first name two people share put everyone's work on one of them (0.63.2), so that's no longer asked for all of it at once.
        return OwnerNames.checks(work, known: people.map(\.name), teams: knowHow.areas, me: updateName, settled: settled)
            .filter { if case .short(_, let could) = $0.kind { return could.count == 1 } else { return true } }
    }

    /// The user said two names are one person: every action, risk, team and the people list take the right one. One Undo.
    func sameName(_ from: String, _ to: String) {
        let k = OwnerNames.key(from)
        guard k != OwnerNames.key(to) || from != to else { return }
        UndoCenter.shared.together("\(from) is \(to)") {
            PersonPhotos.shared.rename(from, to: to)
            var changed: [(meeting: UUID, before: ActionItem, after: ActionItem)] = []
            for m in meetings where (m.actions ?? []).contains(where: { ($0.owner.map { OwnerNames.renamed($0, from: from, to: to) } ?? "") != ($0.owner ?? "") }) {
                var now = m
                for i in (now.actions ?? []).indices {
                    guard let before = now.actions?[i], let o = before.owner else { continue }
                    let new = OwnerNames.renamed(o, from: from, to: to)
                    guard new != o else { continue }
                    now.actions?[i].owner = new
                    if let after = now.actions?[i] { changed.append((m.id, before, after)) }
                }
                save(now)
            }
            if !changed.isEmpty {
                UndoCenter.shared.record("\(from) is \(to)") { [weak self] in
                    guard let self else { return }
                    for (id, list) in Dictionary(grouping: changed, by: { $0.meeting }) {
                        guard var back = self.meeting(id) else { continue }
                        for c in list { if let i = back.actions?.firstIndex(where: { $0.id == c.before.id }) { back.actions?[i].takeOut(c.after, before: c.before) } }
                        self.save(back)
                    }
                }
            }
            // The right spelling joins the people list, so the AI is given it from now on.
            var list = people.filter { OwnerNames.key($0.name) != k }
            let role = people.first { OwnerNames.key($0.name) == k }?.role ?? ""
            if let i = list.firstIndex(where: { OwnerNames.key($0.name) == OwnerNames.key(to) }) { if list[i].role.isEmpty { list[i].role = role } }
            else { list.append(Person(name: to, role: role)) }
            // The old name stays as another way they're written, so an invite with it isn't somebody new (0.75).
            if from.contains(" "), let i = list.firstIndex(where: { OwnerNames.key($0.name) == OwnerNames.key(to) }) {
                let more = [from] + (people.first { OwnerNames.key($0.name) == k }?.also ?? [])
                list[i].also = (list[i].also ?? []) + more.filter { n in n != list[i].name && !(list[i].also ?? []).contains(n) }
            }
            if list != people { changePeople("\(from) is \(to)", list) }
            for a in knowHow.areas where a.everyone.contains(where: { OwnerNames.key($0) == k }) {
                changeArea(a.id, label: "\(from) is \(to)") { area in
                    if area.lead.map(OwnerNames.key) == k { area.lead = to }
                    var seen = Set([area.lead.map(OwnerNames.key) ?? ""])
                    area.members = area.members.map { OwnerNames.key($0) == k ? to : $0 }.filter { seen.insert(OwnerNames.key($0)).inserted }
                }
            }
            for c in knowHow.covers where OwnerNames.key(c.person) == k { removeCover(c); setCover(to, area: c.area, project: c.project, c.yes) }
            for p in projects where p.items.contains(where: { $0.roamOwner.map(OwnerNames.key) == k }) {
                editProject(p.name, label: "\(from) is \(to)") { page in
                    for i in page.items.indices where page.items[i].roamOwner.map(OwnerNames.key) == k { page.items[i].roamOwner = to }
                }
            }
            // Who leads a project, and their place on the organization (0.35).
            for p in projects where p.lead.map(OwnerNames.key) == k { editProject(p.name, label: "\(from) is \(to)") { $0.lead = to } }
            if let was = orgMap, was.boxes.contains(where: { OwnerNames.key($0.title) == k }) {
                var m = was
                m.join(from, into: to)
                saveMap(m, label: "\(from) is \(to)")
            }
        }
    }
}

/// An update to send (0.12): morning, evening, weekly, for leaders or in one line. Written on the device from what's stored; a line
/// nobody has confirmed says so.
struct UpdateView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var kind: DailyUpdate.Kind
    @AppStorage("updateView") private var viewRaw = DailyUpdate.View.project.rawValue
    /// A team's id, or "" for every team.
    @AppStorage("updateTeam") private var teamRaw = ""
    @AppStorage("namesSettled") private var settledRaw = ""
    @State private var checking = false
    @AppStorage("reportLeftOut") private var leftOutRaw = ""
    @State private var editing = false
    @State private var text = ""
    @State private var copied = false
    @State private var sentIt = false

    /// Asking for one in words, instead of a ready-made kind (0.39).
    @State private var asking: Bool
    private let report: UUID?
    /// End of sprint, a report for each project (0.46).
    @State private var sprint: Bool
    private let wide: Bool

    init(kind: DailyUpdate.Kind? = nil, report: UUID? = nil, sprint: Bool = false, wide: Bool = false) {
        _asking = State(initialValue: kind == nil)
        _sprint = State(initialValue: sprint)
        self.report = report
        self.wide = wide
        let hour = Calendar.current.component(.hour, from: Date())
        _kind = State(initialValue: kind ?? (hour < 13 ? .morning : .evening))
    }

    private var leftOut: Set<String> { Set(leftOutRaw.split(separator: "\n").map(String.init)) }
    private var pages: [ProjectStatus] { (kind == .leadership ? store.projectsForLeaders : store.projectsForUpdates).filter { store.follow.level($0.name) != .nothing } }
    private var chosen: [ProjectStatus] { pages.filter { !leftOut.contains(MeetingLibrary.key($0.name)) } }

    private var view: DailyUpdate.View { DailyUpdate.View(rawValue: viewRaw) ?? .project }
    private var team: FunctionalArea? { view == .team ? nil : store.knowHow.areas.first { $0.id == teamRaw } }
    /// The week by project is the full report; everything else is written the same way as the morning's and evening's.
    private var asReport: Bool { !kind.hasViews || (kind == .weekly && view == .project && team == nil) }
    private var checks: [OwnerNames.Check] { store.namesToCheck(settled: Set(settledRaw.split(separator: "\n").map(String.init))) }

    private var parts: [DailyUpdate.Part] {
        let all = store.updateActions(since: DailyUpdate.start(kind, now: Date()))
        if view == .project { return DailyUpdate.byProject(kind, pages: chosen, actions: all, team: team?.id) }
        let list = leftOut.isEmpty ? all : all.filter { a in !a.projects.contains { p in leftOut.contains(MeetingLibrary.key(store.project(named: p)?.name ?? p)) } }
        if view == .team { return DailyUpdate.byTeam(list, teams: store.knowHow.areas) }
        return DailyUpdate.byPerson(kind, actions: list, me: store.updateName, team: team?.id, home: { n in store.knowHow.area(of: n).map(\.name) })
    }

    private func write(_ parts: [DailyUpdate.Part]) -> String {
        asReport ? StatusReport.compose(chosen, format: kind.format, signals: { store.statusSignals($0) }) : DailyUpdate.text(kind, parts: parts, filter: team?.name)
    }

    var body: some View {
        let all = asking || asReport ? [] : parts
        let written = asking ? "" : write(all)
        let now = editing ? text : written
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle("Reports")
                kinds
                if sprint { SprintDesk(wide: wide) } else if asking { ReportDesk(wide: wide, start: report) } else {
                if kind.hasViews {
                    Picker("By", selection: $viewRaw) { ForEach(DailyUpdate.View.allCases) { Text($0.rawValue).accessibilityLabel("By \($0.rawValue.lowercased())").tag($0.rawValue) } }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
                }
                FlowButtons {
                    projectMenu
                    if kind.hasViews, view != .team, !store.knowHow.areas.isEmpty { teamMenu }
                }
                if kind.hasViews, view != .project { names }
                if editing {
                    TextEditor(text: $text).font(Theme.body).scrollContentBackground(.hidden).frame(minHeight: 320).padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                        .accessibilityLabel("The update, in your words")
                } else if !asReport { daily(all) } else {
                    ReadingText(written.isEmpty ? "No project to report on yet." : written).glassCard()
                    let gaps = chosen.flatMap { p in p.openGaps.map { "\(p.name): \($0)" } }
                    if !gaps.isEmpty {
                        DeskCard(title: "CAN'T SAY YET · \(gaps.count)") { ForEach(gaps.prefix(6), id: \.self) { Text($0).font(Theme.caption).foregroundStyle(Theme.ink) } }
                    }
                }
                }
            }
            .padding(20)
            .frame(maxWidth: asReport && !asking ? 760 : 1140, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if !asking { FlowButtons {
                Button(editing ? "Start over" : "Change words") {
                    if editing { editing = false } else { text = written; editing = true }
                }
                .buttonStyle(SmallButtonStyle(primary: false))
                ShareLink(item: now) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }.accessibilityLabel("Share")
                if !sentIt { Button("I sent this") { store.sent(now, to: kind == .leadership ? "Leaders" : "People who get my \(kind.rawValue.lowercased()) update", projects: chosen.map(\.name)); sentIt = true; Platform.announce("Kept") }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Jonas tells you when something in it stops being true") }
                Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = now; copied = true; Platform.announce("Copied") }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: asReport ? 760 : 1040).frame(maxWidth: .infinity)
            .background(Theme.surface) }
        }
        .screenBackground()
        .deskPageTitle("Reports")
        .onChange(of: now) { _, _ in copied = false; sentIt = false }
        // Another kind is another update: words changed for one don't carry over.
        .onChange(of: kind) { _, _ in editing = false }
        .onChange(of: viewRaw) { _, _ in editing = false }
        .onChange(of: teamRaw) { _, _ in editing = false }
        .sheet(isPresented: $checking) { NamesToCheck(settledRaw: $settledRaw).environmentObject(store).sheetStyle() }
    }

    private var kinds: some View {
        FlowButtons {
            capsule("Your own", on: asking && !sprint) { asking = true; sprint = false }
            capsule("End of sprint", on: sprint) { asking = true; sprint = true }
            ForEach(DailyUpdate.Kind.allCases) { k in capsule(k.rawValue, on: !asking && kind == k) { kind = k; asking = false; sprint = false } }
        }
    }

    private func capsule(_ words: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(words).font(Theme.callout.weight(.semibold)).foregroundStyle(on ? Theme.onAccent : Theme.ink).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Capsule().fill(on ? Theme.accent : Theme.surfaceRaised))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var projectMenu: some View {
        Menu {
            ForEach(pages) { p in
                Toggle(p.name, isOn: Binding(get: { !leftOut.contains(MeetingLibrary.key(p.name)) }, set: { on in
                    var s = leftOut
                    if on { s.remove(MeetingLibrary.key(p.name)) } else { s.insert(MeetingLibrary.key(p.name)) }
                    leftOutRaw = s.sorted().joined(separator: "\n")
                }))
            }
        } label: { filter(chosen.count == pages.count ? "Every project" : "\(chosen.count) of \(pages.count) projects", on: chosen.count != pages.count) }
        .accessibilityLabel("Projects: \(chosen.count == pages.count ? "every project" : "\(chosen.count) of \(pages.count)")")
    }

    private var teamMenu: some View {
        Menu {
            Button("Every team") { teamRaw = "" }
            Divider()
            ForEach(store.knowHow.areas) { a in Button(a.name) { teamRaw = a.id } }
        } label: { filter(team?.name ?? "Every team", on: team != nil) }
        .accessibilityLabel("Team: \(team?.name ?? "every team")")
    }

    private func filter(_ words: String, on: Bool) -> some View {
        HStack(spacing: 6) {
            Text(words).lineLimit(1)
            Image(systemName: "chevron.down").font(Theme.caption2.weight(.semibold)).accessibilityHidden(true)
        }
        .font(Theme.callout.weight(.semibold)).foregroundStyle(on ? Theme.onAccent : Theme.ink)
        .padding(.horizontal, 14).frame(minHeight: 44)
        .background(Capsule().fill(on ? Theme.accent : Theme.surfaceRaised))
    }

    @ViewBuilder private var names: some View {
        let list = checks
        if let c = list.first {
            DeskCard {
                NameCheckRow(check: c, settledRaw: $settledRaw)
                if list.count > 1 { Button("\(list.count - 1) more \(list.count == 2 ? "name" : "names") to check") { checking = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            }
        }
    }

    @ViewBuilder private func daily(_ all: [DailyUpdate.Part]) -> some View {
        if all.isEmpty { Text(view == .project && team == nil ? "No project to report on yet." : "No work to report here.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        if view == .team, store.knowHow.areas.isEmpty { Text("Name your teams in People, and work is sorted into them.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(all) { part($0) }
        }
        Text("From your meetings and what you ticked off on this \(Platform.deviceWord). Nothing is sent to write it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    private func part(_ p: DailyUpdate.Part) -> some View {
        DeskCard {
            VStack(alignment: .leading, spacing: 1) {
                Text(p.name).font(Theme.heading()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if !p.under.isEmpty { Text(p.under).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
            if p.rows.isEmpty { Text("Nothing heard").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(DailyUpdate.Row.Head.allCases, id: \.self) { h in
                let rows = p.rows.filter { $0.head == h }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(h.rawValue).font(Theme.caption.weight(.semibold)).foregroundStyle(h == .blocked ? Theme.warning : Theme.accentText)
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(r.text).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                if !r.note.isEmpty || !r.confirmed {
                                    let unsure = r.confirmed ? "" : r.note.isEmpty ? "not confirmed" : ", not confirmed"
                                    (Text(r.note).foregroundColor(h == .blocked ? Theme.warning : Theme.inkSecondary) + Text(unsure).foregroundColor(Theme.warning))
                                        .font(Theme.caption).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Names

/// One question about a name (0.15). An answer changes every action it's on, with Undo.
struct NameCheckRow: View {
    let check: OwnerNames.Check
    @Binding var settledRaw: String
    @EnvironmentObject private var store: MeetingStore

    private var actions: String { check.count == 1 ? "1 action" : "\(check.count) actions" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch check.kind {
            case .spelling(let a, let b):
                title("Are \(a) and \(b) one person?", "\(actions) between them. Which spelling is right?")
                FlowButtons {
                    Button(a) { store.sameName(b, a) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityLabel("One person, spelled \(a)")
                    Button(b) { store.sameName(a, b) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("One person, spelled \(b)")
                    Button("Two people") { settle() }.buttonStyle(SmallButtonStyle(primary: false))
                }
            case .short(let n, let could):
                title(could.count == 1 ? "Is \u{201C}\(n)\u{201D} \(could[0])?" : "Who is \u{201C}\(n)\u{201D}?", actions)
                FlowButtons {
                    ForEach(could, id: \.self) { f in Button(could.count == 1 ? "Yes" : f) { store.sameName(n, f) }.buttonStyle(SmallButtonStyle(primary: f == could.first)) }
                    Button("Someone else") { settle() }.buttonStyle(SmallButtonStyle(primary: false))
                }
            case .team(let n, let t):
                title("Which team is \(n) in?", "\(check.count) of their actions \(check.count == 1 ? "is" : "are") \(t)")
                FlowButtons {
                    Button(t) { join(n, t) }.buttonStyle(SmallButtonStyle(primary: true))
                    Menu { ForEach(store.knowHow.areas.filter { $0.name != t }) { a in Button(a.name) { join(n, a.name) } } } label: {
                        Text("Another\u{2026}").font(Theme.Pic.button).foregroundStyle(Theme.ink).padding(.horizontal, 17).frame(minHeight: 49)
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Rectangle())
                    }
                    Button("None") { settle() }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(sub).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func join(_ n: String, _ t: String) {
        store.changeArea(Subject.key(t), label: "\(n) is in \(t)") { a in if !a.everyone.contains(where: { OwnerNames.key($0) == OwnerNames.key(n) }) { a.members.append(n) } }
    }

    /// Not asked again on this device.
    private func settle() {
        let id = check.id
        settledRaw = settledRaw.isEmpty ? id : settledRaw + "\n" + id
        UndoCenter.shared.record("Won't ask that again") {
            let key = "namesSettled"
            let left = (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "\n").map(String.init).filter { $0 != id }
            UserDefaults.standard.set(left.joined(separator: "\n"), forKey: key)
        }
    }
}

/// Every name to check, one under another.
struct NamesToCheck: View {
    @Binding var settledRaw: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = store.namesToCheck(settled: Set(settledRaw.split(separator: "\n").map(String.init)))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    deskTitle("Names to check", "Speech is spelled the way it sounds. You decide.")
                    if list.isEmpty { Text("All done.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(list) { c in DeskCard { NameCheckRow(check: c, settledRaw: $settledRaw) } }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) { InlineUndo().padding(.horizontal, 16) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
