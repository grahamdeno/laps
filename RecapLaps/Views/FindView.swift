import SwiftUI

extension MeetingStore {
    /// Everything on this device that matches, a few of each kind. Nothing is sent.
    func find(_ query: String) -> [Finder.Hit] {
        let want = Finder.words(query)
        guard !want.isEmpty else { return [] }
        var out: [Finder.Hit] = []
        for p in projects where ([p.name] + p.aliases).contains(where: { Finder.matches($0, want) }) {
            out.append(.init(id: "p-" + p.id, kind: .project, title: p.name, detail: p.level.words, name: p.name))
        }
        var seen = Set<String>()
        for name in people.map(\.name) + knowHow.areas.flatMap(\.everyone) where Finder.matches(([name] + (people.first { $0.name == name }?.others ?? [])).joined(separator: " "), want) && seen.insert(KnowHow.plain(name)).inserted {
            let role = people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? ""
            out.append(.init(id: "n-" + KnowHow.plain(name), kind: .person, title: GoesBy.shown(name), detail: GoesBy.shown(name) == name ? role : [name, role].filter { !$0.isEmpty }.joined(separator: ". "), name: name))
        }
        let meetings = keptMeetings.sorted { $0.startedAt > $1.startedAt }
        var acts: [Finder.Hit] = []
        for m in meetings {
            for a in m.actions ?? [] where !a.isDismissed && Finder.matches(a.text + " " + (a.owner ?? ""), want) {
                acts.append(.init(id: "a-" + a.id.uuidString, kind: .action, title: a.text,
                                  detail: [a.done ? "Done" : a.mine == true ? "Yours" : a.owner ?? "Nobody yet", m.title].joined(separator: " · "), meetingID: m.id))
            }
        }
        out += acts.prefix(6)
        var asks: [Finder.Hit] = []
        for p in projects {
            for g in p.answered where Finder.matches(g.text + " " + (g.answer ?? ""), want) {
                asks.append(.init(id: "g-" + p.id + g.key, kind: .question, title: g.text, detail: g.answer ?? "", name: p.name))
            }
            for g in p.openGaps where Finder.matches(g, want) {
                asks.append(.init(id: "q-" + p.id + g, kind: .question, title: g, detail: "Not answered yet · \(p.name)", name: p.name))
            }
        }
        out += asks.prefix(5)
        var lines: [Finder.Hit] = []
        for p in projects {
            for i in p.items where i.kind != .ask && Finder.matches(i.text, want) {
                lines.append(.init(id: "i-" + i.id.uuidString, kind: .risk, title: i.text, detail: "\(i.kind.single.capitalized) · \(p.name)", name: p.name))
            }
        }
        out += lines.prefix(5)
        for m in search(query).prefix(6) {
            let heard = m.laps.lazy.compactMap { Finder.sentence($0.transcript, for: query) }.first
            let said = Finder.sentence(m.summary ?? "", for: query) ?? heard
            out.append(.init(id: "m-" + m.id.uuidString, kind: .meeting, title: m.title,
                             detail: [ShelfView.day(m.startedAt), said.map { String($0.prefix(160)) }].compactMap { $0 }.joined(separator: " · "), meetingID: m.id, said: heard))
        }
        for j in jira.items.filter({ Finder.matches($0.key + " " + $0.summary, want) }).prefix(5) {
            out.append(.init(id: "j-" + j.key, kind: .jira, title: j.summary, detail: "\(j.type) · \(j.status)", name: j.key))
        }
        for d in askDiscussions.filter({ d in Finder.matches(d.turns.map { $0.question }.joined(separator: " "), want) }).prefix(3) {
            out.append(.init(id: "d-" + d.id.uuidString, kind: .talk, title: d.title, detail: d.scopeValue.words(keptMeetings), name: d.id.uuidString))
        }
        return out
    }
}

/// Find or ask (0.12): one box. What's on the device shows as you type; asking Jonas is the first line. Empty, it's the way to everything
/// that isn't a place of its own.
struct FindPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    let follow: () -> Void
    var settings: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    /// Words brought along from the Meetings page (0.55).
    static var first = ""
    @State private var query = ""
    @State private var hits: [Finder.Hit] = []
    @State private var adding = false
    @State private var people = false
    @FocusState private var typing: Bool

    private var clean: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                    TextField("Ask or find", text: $query).textFieldStyle(.plain).focused($typing).submitLabel(.go).onSubmit { ask() }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44) }
                            .buttonStyle(.plain).accessibilityLabel("Clear")
                    }
                }
                .padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 0)
                .frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                if clean.isEmpty { browse } else { results }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .deskPageTitle("Ask or find")
        .task {
            if query.isEmpty, !Self.first.isEmpty { query = Self.first; Self.first = ""; return }
            // Once the page has arrived, so the keyboard doesn't fight the push.
            try? await Task.sleep(nanoseconds: 350_000_000)
            if query.isEmpty { typing = true }
        }
        .task(id: query) {
            guard !clean.isEmpty else { hits = []; return }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            hits = store.find(clean)
        }
    }

    private func ask() {
        guard !clean.isEmpty else { return }
        typing = false
        push(.newDiscussion(clean, "all"))
    }

    @ViewBuilder private var results: some View {
        Button(action: ask) { PlaceRow(title: "Ask Jonas: \u{201C}\(clean)\u{201D}", detail: "An answer from everything you've recorded", symbol: "sparkles") }.buttonStyle(.plain)
        let found = Array(doors.filter { Finder.names($0.title + " " + $0.also, clean) }.prefix(4))
        if !found.isEmpty {
            Text("GO TO").sectionLabel().padding(.top, 8).accessibilityAddTraits(.isHeader)
            ForEach(found) { d in Button(action: d.open) { PlaceRow(title: d.title, detail: d.detail, symbol: d.symbol) }.buttonStyle(.plain) }
        }
        ForEach(Finder.Hit.Kind.allCases, id: \.self) { k in
            let list = hits.filter { $0.kind == k }
            if !list.isEmpty {
                Text(k.rawValue).sectionLabel().padding(.top, 8).accessibilityAddTraits(.isHeader)
                ForEach(list) { h in Button { open(h) } label: { PlaceRow(title: h.title, detail: h.detail, kind: mark(h)) }.buttonStyle(.plain) }
            }
        }
        if hits.isEmpty, found.isEmpty { Text("Nothing on this \(Platform.deviceWord) says that. Ask Jonas to look by meaning.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(.top, 6) }
    }

    /// The app's own pages, found by name or by what else people call them (0.32).
    private struct Door: Identifiable { let title: String; let detail: String; let symbol: String; let also: String; let open: () -> Void; var id: String { title } }

    private var doors: [Door] {
        func door(_ t: String, _ d: String, _ s: String, _ also: String, _ r: DeskRoute) -> Door { Door(title: t, detail: d, symbol: s, also: also, open: { push(r) }) }
        var out = [
            door("Jira", "What to fix, new tickets and the roadmap", "list.bullet.rectangle", "tickets triage export import backlog epics stories roadmap", .jira),
            door("Everyone", "By team, and how to reach them", "person.2", "people team teams names address email emails", .everyone),
            door("How we\u{2019}re organized", "Your organization, teams and projects, drawn as you talk", "point.3.connected.trianglepath.dotted", "explain my work org organization chart map maps structure mermaid hiring", .explain),
            door("Who is on what", "Everyone, by project and team", "person.3", "cover covers people assignments", .whoOnWhat),
            door("Across projects", "People two projects need at once", "arrow.triangle.branch", "shared capacity conflicts", .across),
            door("To check", "Everything your meetings produced that has no place yet", "tray.and.arrow.down", "inbox maybe", .inbox),
            door("Reports", "Ask for any report, or morning, evening, weekly, 2 weeks", "doc.plaintext", "update updates biweekly report reports status brief leadership boss", .update("")),
            door("Meetings", "By series, date or project", "waveform", "recordings history past transcripts series", .allMeetings),
            door("Gone quiet", "What nobody has answered", "clock.badge.questionmark", "follow ups followups waiting nudge", .quiet),
            door("What Jonas has learned", "Your rules, and what you corrected", "lightbulb", "rules notes thumbs teach", .learned),
            door("Bring in old meetings", "From Teams, Plaud or another recorder", "square.and.arrow.down.on.square", "plaud teams word docx transcript import", .oldMeetings),
            door("Archived", "Meetings you put away", "archivebox", "archive", .archived),
            door("Recently Deleted", "Kept 30 days", "trash", "restore undelete trash", .deleted),
        ]
        if store.isOn(.jobs) { out.append(door("Give Jonas a job", "A pre-mortem, an agenda, or anything you need done", "sparkles", "jobs agenda premortem", .jobs)) }
        out.append(Door(title: "Settings", detail: "AI key, voices, reminders and what leaves this \(Platform.deviceWord)", symbol: "gearshape",
                        also: "key voice voices reminders glossary privacy drive icloud haptics undo recent changes name look dark light", open: settings))
        out.append(Door(title: "Follow a meeting", detail: "One being recorded on another device", symbol: "ipad.and.iphone", also: "code link devices second screen", open: follow))
        return out
    }

    private func mark(_ h: Finder.Hit) -> ThingKind {
        switch h.kind {
        case .project: return .project
        case .person: return .person
        case .action: return .action
        case .question, .talk: return .question
        case .risk: return store.top(ThingRef(kind: "line", id: String(h.id.dropFirst(2))))?.kind ?? .risk
        case .meeting: return .meeting
        case .jira: return .ticket
        }
    }

    private func open(_ h: Finder.Hit) {
        switch h.kind {
        case .project: push(.project(h.name))
        // Its own page, with its conversation (0.83).
        case .risk: push(.thing("line", String(h.id.dropFirst(2))))
        case .action: push(.thing("action", String(h.id.dropFirst(2))))
        case .person: push(.person(h.name))
        case .question: push(.project(h.name))
        case .meeting:
            guard let id = h.meetingID else { return }
            LookedFor.words[id] = h.said
            push(.meeting(id))
        case .jira: push(.jiraItem(h.name))
        case .talk: if let id = UUID(uuidString: h.name) { push(.discussion(id)) }
        }
    }

    @ViewBuilder private var browse: some View {
        go("Ask Jonas", "Ask, think out loud, or say what changed", "bubble.left.and.text.bubble.right", .newDiscussion("", "all"))
        let recent = store.askDiscussions
        if !recent.isEmpty {
            Text("YOU ASKED").sectionLabel().padding(.top, 8)
            ForEach(recent.prefix(3)) { d in Button { push(.discussion(d.id)) } label: { PlaceRow(title: d.title, detail: d.scopeValue.words(store.keptMeetings)) }.buttonStyle(.plain) }
            if recent.count > 3 { go("Everything you asked", "\(recent.count) conversations", nil, .discussions) }
        }
        WhoForWhat(push: push)
        Text("YOUR ORGANIZATION").sectionLabel().padding(.top, 8)
        go("How we\u{2019}re organized", "The chart: who works for whom, drawn as you talk", "point.3.connected.trianglepath.dotted", .explain)
        go("Everyone", store.everyone.count == 1 ? "1 person, by team" : "\(store.everyone.count) people, by team", "person.2", .everyone)
        go("Who is on what", "Every team on every project", "person.3", .whoOnWhat)
        let unknown = store.peopleWithNoTeam.count
        if unknown > 0, !store.knowHow.areas.isEmpty { PageLink { TeamSortPage(wide: wide).roomForBar() } label: { PlaceRow(title: "Not known yet", detail: "\(unknown) \(unknown == 1 ? "person" : "people") without a team", symbol: "person.fill.questionmark") }.buttonStyle(.plain) }
        Button { people = true } label: { PlaceRow(title: "Add or update people", detail: "Type, paste, or give me a chart", symbol: "person.badge.plus") }.buttonStyle(.plain)
            .sheet(isPresented: $people) { OrgSetupView().environmentObject(store).sheetStyle() }
        Text("GO TO").sectionLabel().padding(.top, 8)
        go("Meetings", "By series, date or project", "waveform", .allMeetings)
        if wide { go("Today's calendar", "Prep for each meeting", "calendar", .prep) }
        go("To check", "Everything your meetings produced that has no place yet", "tray.and.arrow.down", .inbox)
        go("Reports", "Ask for any report, or morning, evening, weekly, 2 weeks", "doc.plaintext", .update(""))
        Button(action: follow) { PlaceRow(title: "Follow a meeting", detail: "One being recorded on another device", symbol: "ipad.and.iphone") }.buttonStyle(.plain)
        Button { adding = true } label: { PlaceRow(title: "Add a Teams transcript", detail: "For a call you didn't record, or to get exact names", symbol: "doc.text") }.buttonStyle(.plain)
            .sheet(isPresented: $adding) { TranscriptImportView { push(.meeting($0)) }.environmentObject(store).sheetStyle() }
        go("Bring in old meetings", "From Teams, Plaud or another recorder", "square.and.arrow.down.on.square", .oldMeetings)
        if store.isOn(.jobs) { go("Give Jonas a job", "A pre-mortem, an agenda, or anything you need done", "sparkles", .jobs) }
        Button(action: settings) { PlaceRow(title: "Settings", detail: "AI key, voices, reminders and what leaves this \(Platform.deviceWord)", symbol: "gearshape") }.buttonStyle(.plain)
        go("Archived", nil, "archivebox", .archived)
        go("Recently Deleted", nil, "trash", .deleted)
    }

    private func go(_ t: String, _ d: String?, _ s: String?, _ r: DeskRoute) -> some View {
        Button { push(r) } label: { PlaceRow(title: t, detail: d, symbol: s) }.buttonStyle(.plain)
    }
}
