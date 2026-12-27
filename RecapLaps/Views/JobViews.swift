import SwiftUI

// Give Jonas a job (0.22): the user's own piece of work or a ready-made one. Each result says what it rests on, and nothing is added without a tap.

/// The page: what do you need done, ready-made jobs, what's being worked on, and what's ready.
struct JobsPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var jobs = Jobs.shared
    @StateObject private var voice = VoiceTalk()
    @State private var words = ""
    @State private var all = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Give Jonas a job")
                if wide { DeskColumns { own; readyMade } right: { made } } else { own; readyMade; made }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Jobs")
        .onDisappear { voice.cancel() }
    }

    @ViewBuilder private var own: some View {
        VoiceStatus(voice: voice)
        HStack(spacing: 8) {
            TextField("What do you need done?", text: $words, axis: .vertical).lineLimit(2...6).font(Theme.callout).padding(12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            TalkButton(voice: voice, terms: { store.spokenTerms }) { words = $0 }
        }
        if !clean.isEmpty {
            Button("Start") { Jobs.shared.start(JobAsk(kind: .own, words: clean), store: store); words = "" }.buttonStyle(SmallButtonStyle(primary: true))
            Text("Jonas looks up what it needs, and what it looks up goes to the AI.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }
    private var clean: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var readyMade: some View {
        let kinds = JobKind.ready.filter { store.isOn($0) }
        if !kinds.isEmpty {
            Text("READY-MADE").sectionLabel()
            ForEach(kinds) { k in Button { push(.jobStart(k, "")) } label: { PlaceRow(title: k.title, detail: k.detail, symbol: k.symbol) }.buttonStyle(.plain) }
        }
    }

    @ViewBuilder private var made: some View {
        if !jobs.working.isEmpty {
            Text("WORKING ON").sectionLabel()
            ForEach(jobs.working) { w in Button { push(.job(w.id)) } label: { PlaceRow(title: w.title, detail: JobProgress.line(w.state), symbol: "hourglass") }.buttonStyle(.plain) }
        }
        let runs = store.work.runs.sorted { $0.madeAt > $1.madeAt }
        if !runs.isEmpty {
            Text("READY").sectionLabel()
            ForEach(all ? runs : Array(runs.prefix(5))) { r in
                Button { push(.job(r.id)) } label: { PlaceRow(title: r.title, detail: "Made \(ShelfView.day(r.madeAt).replacingOccurrences(of: "Today", with: "today"))", symbol: r.kind.symbol) }.buttonStyle(.plain)
                    .contextMenu { Button("Delete", role: .destructive) { store.deleteRun(r.id) } }
                    .accessibilityAction(named: "Delete") { store.deleteRun(r.id) }
            }
            if runs.count > 5 { Button(all ? "Show fewer" : "Show all \(runs.count)") { all.toggle() }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
        } else if wide, jobs.working.isEmpty { Text("What Jonas makes shows here.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
    }
}

/// The few things a ready-made job needs.
struct JobStart: View {
    let kind: JobKind
    var project = ""
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var chosen = ""
    @State private var ahead = "3 months"
    @State private var count = 8
    @State private var days = 14
    @State private var readers: Set<String> = ["Leaders", "The team", "The customer"]
    @State private var purpose = ""
    @State private var minutes = 30
    @State private var meeting: UpcomingMeeting?

    private static let allReaders = ["Leaders", "The team", "The customer"]
    private var names: [String] { store.products.map(\.name).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(kind.title)
                Text(about).font(Theme.callout).foregroundStyle(Theme.ink)
                options
                Button("Start") { push(.job(Jobs.shared.start(ask, store: store))) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(!ok)
                Text(sends).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(16).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle(kind.title)
        .onAppear { if chosen.isEmpty { chosen = store.project(named: project)?.name ?? names.first ?? "" } }
    }

    @ViewBuilder private var options: some View {
        switch kind {
        case .premortem: projects; pick("HOW FAR AHEAD?", ["1 month", "3 months", "6 months"], $ahead)
        case .retro: projects; pick("HOW FAR BACK?", [(7, "1 week"), (14, "2 weeks"), (30, "1 month"), (90, "3 months")], $days)
        case .themes: pick("WHICH MEETINGS?", [(8, "Last 8"), (15, "Last 15"), (30, "Last 30")], $count)
        case .audiences:
            projects
            Text("WHO IS IT FOR?").sectionLabel()
            FlowButtons {
                ForEach(Self.allReaders, id: \.self) { r in
                    Button(r) { if readers.contains(r) { readers.remove(r) } else { readers.insert(r) } }.buttonStyle(SmallButtonStyle(primary: readers.contains(r))).accessibilityAddTraits(readers.contains(r) ? .isSelected : [])
                }
            }
        case .agenda:
            let today = CalendarReminders.shared.todaysMeetings(now: Date()).filter { $0.start > Date() }
            if !today.isEmpty {
                Text("FOR A MEETING TODAY").sectionLabel()
                FlowButtons {
                    ForEach(today, id: \.self) { m in Button("\(m.title), \(m.start.formatted(date: .omitted, time: .shortened))") { use(m) }.buttonStyle(SmallButtonStyle(primary: meeting == m)) }
                }
            }
            Text("WHAT IS IT FOR?").sectionLabel()
            TextField("Decide whether to move the date", text: $purpose, axis: .vertical).lineLimit(1...4).font(Theme.callout).padding(12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            projects
            pick("HOW LONG?", [(15, "15 min"), (30, "30 min"), (45, "45 min"), (60, "1 hour")], $minutes)
        case .own: EmptyView()
        }
    }

    @ViewBuilder private var projects: some View {
        Text("WHICH PROJECT?").sectionLabel()
        if names.isEmpty { Text("Name a project first, under Projects.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        FlowButtons { ForEach(names, id: \.self) { n in Button(n) { chosen = n }.buttonStyle(SmallButtonStyle(primary: chosen == n)).accessibilityAddTraits(chosen == n ? .isSelected : []) } }
    }
    private func pick(_ title: String, _ list: [String], _ value: Binding<String>) -> some View { pick(title, list.map { ($0, $0) }, value) }
    private func pick<V: Hashable>(_ title: String, _ list: [(V, String)], _ value: Binding<V>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).sectionLabel()
            FlowButtons { ForEach(list, id: \.0) { v in Button(v.1) { value.wrappedValue = v.0 }.buttonStyle(SmallButtonStyle(primary: value.wrappedValue == v.0)).accessibilityAddTraits(value.wrappedValue == v.0 ? .isSelected : []) } }
        }
    }

    private func use(_ m: UpcomingMeeting) {
        meeting = m
        if purpose.isEmpty { purpose = m.title }
        if let e = m.end { minutes = [15, 30, 45, 60].min { abs(Double($0) * 60 - e.timeIntervalSince(m.start)) < abs(Double($1) * 60 - e.timeIntervalSince(m.start)) } ?? 30 }
        var x = Meeting.new(startedAt: m.start)
        x.title = m.title
        x.attendees = m.attendees
        if let p = MeetingFocus.project(x, projects: store.projects, past: store.keptMeetings).flatMap({ store.project(named: $0) }) { chosen = p.name }
    }

    private var ok: Bool {
        switch kind {
        case .themes: return true
        case .agenda: return !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .audiences: return !chosen.isEmpty && !readers.isEmpty
        default: return !chosen.isEmpty
        }
    }
    private var ask: JobAsk {
        var a = JobAsk(kind: kind, project: kind == .themes || chosen.isEmpty ? nil : chosen)
        a.words = purpose
        a.minutes = minutes
        a.people = meeting?.attendees ?? []
        a.count = count
        a.days = days
        a.detail = kind == .premortem ? ahead : kind == .audiences ? NextStep.list(Self.allReaders.filter(readers.contains)) : kind == .retro ? "the last \(days) days" : ""
        return a
    }
    private var about: String {
        switch kind {
        case .premortem: return "Jonas imagines the project failed, then works back from your own records to why."
        case .agenda: return "The hardest decision first, with time for each part."
        case .themes: return "What more than one meeting raised, with every time it came up."
        case .audiences: return "One version for each reader. The facts stay the same, and each says what it leaves out."
        case .retro: return "What went well, what got in the way, and what to try. A starting point for the team, not the answer."
        case .own: return ""
        }
    }
    private var sends: String {
        switch kind {
        case .themes: return "The records of those meetings go to the AI once."
        case .agenda: return "The project's page, its last 3 meetings and what the people coming owe go to the AI once."
        case .retro: return "The project's page and its meetings in that time go to the AI once."
        default: return "The project's page and history go to the AI once."
        }
    }
}

/// What a job is doing now: only steps that really happen.
struct JobProgress: View {
    let state: Jobs.Working.State
    static func line(_ s: Jobs.Working.State) -> String {
        switch s {
        case .waiting: return "Waiting its turn"
        case .reading: return "Reading your records"
        case .writing: return "Working it out"
        case .checking: return "Checking what each part rests on"
        case .failed(let w): return w
        }
    }
    var body: some View {
        let at: Int = { switch state { case .waiting: return -1; case .reading: return 0; case .writing: return 1; case .checking: return 2; case .failed: return -1 } }()
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array([Jobs.Working.State.reading, .writing, .checking].enumerated()), id: \.offset) { n, s in
                HStack(spacing: 12) {
                    Image(systemName: n < at ? "checkmark.circle.fill" : n == at ? "circle.dotted.circle" : "circle").font(Theme.iconLarge).foregroundStyle(n < at ? Theme.live : n == at ? Theme.accentText : Theme.inkFaint)
                    Text(Self.line(s)).font(Theme.callout.weight(n == at ? .semibold : .regular)).foregroundStyle(n <= at ? Theme.ink : Theme.inkSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            Text("You can leave this page. Keep Jonas open until it's done.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .glassCard()
    }
}

/// One job: at work, or done.
struct JobPage: View {
    let id: UUID
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var jobs = Jobs.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let r = store.work.runs.first(where: { $0.id == id }) { JobResult(run: r, wide: wide, push: push, deleted: { dismiss() }) }
                else if let w = jobs.working.first(where: { $0.id == id }) {
                    deskTitle(w.title)
                    if case .failed(let why) = w.state {
                        Text(why).font(Theme.callout).foregroundStyle(Theme.warning)
                        FlowButtons {
                            Button("Try again") { jobs.again(id, store: store) }.buttonStyle(SmallButtonStyle(primary: true))
                            Button("Forget it") { jobs.drop(id); dismiss() }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    } else { JobProgress(state: w.state) }
                } else { Text("This job isn't here any more.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: wide ? 980 : .infinity, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Job")
    }
}

private struct JobResult: View {
    let run: JobRun
    var wide = false
    let push: (DeskRoute) -> Void
    let deleted: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var copied = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var adding: Adding?
    private struct Adding: Identifiable { let id: UUID; let next: JobPart.Next }

    var body: some View {
        deskTitle(run.title, "Made \(ShelfView.day(run.madeAt).replacingOccurrences(of: "Today", with: "today"))" + (run.read.map { ", from \($0) \($0 == 1 ? "meeting" : "meetings")" } ?? ""))
        if let l = run.lead { Text(BriefCard.markdown(l)).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled) }
        if run.kind == .retro { Text("A starting point for the team, not the answer.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        if run.kind == .agenda { agenda }
        else if wide, run.parts.count > 1 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) { ForEach(run.parts) { card($0) } }
        } else { ForEach(run.parts) { card($0) } }
        FlowButtons {
            Button(copied ? "Copied" : "Copy it all") { Platform.pasteboardString = run.text; copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: run.kind == .agenda || run.kind == .own))
            Button("Email it") { mail = OutgoingMail(to: AppSettings.workEmail.isEmpty ? [] : [AppSettings.workEmail], subject: run.title, body: run.text) }.buttonStyle(SmallButtonStyle(primary: false))
            Button("Delete", role: .destructive) { deleted(); store.deleteRun(run.id) }.buttonStyle(SmallButtonStyle(primary: false))
        }
        if let notice { Text(notice).font(Theme.callout).foregroundStyle(Theme.ink) }
        Text("WAS THIS USEFUL?").sectionLabel()
        ThumbBar(kind: "job", target: run.id.uuidString, text: run.text, project: run.project)
            .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 == "Not sent" ? nil : $0 + "." })
            .sheet(item: $adding) { a in
                NewActionView(project: run.project, start: a.next.action, person: a.next.owner.flatMap { MeetingFocus.matchPerson($0, people: store.people)?.name }) { _ in
                    store.setAdded(run.id, a.id, true)
                    if let e = UndoCenter.shared.recent.first?.id { UndoCenter.shared.whenUndone(e) { store.setAdded(run.id, a.id, false) } }
                }
                .environmentObject(store).sheetStyle()
            }
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(run.parts.enumerated()), id: \.element.id) { n, p in
                if n > 0 { Divider().overlay(Theme.hairline) }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        if !p.text.isEmpty { Text(p.text).font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    }
                    Spacer(minLength: 8)
                    if let m = p.minutes { Text("\(m) min").font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize() }
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
        .glassCard()
    }

    private func card(_ p: JobPart) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let g = p.group { Text(g.uppercased()).sectionLabel() }
            if !p.title.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text(p.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    if run.kind == .themes, let of = run.read { Text("\(p.meetings.count) of \(of)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).fixedSize() }
                }
            }
            if !p.text.isEmpty { Text(p.text).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            if let l = p.leftOut { Label("Leaves out: \(l)", systemImage: "eye.slash").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            JobSources(part: p, project: run.project, push: push)
            if p.added == true { Label("On your actions", systemImage: "checkmark").font(Theme.callout).foregroundStyle(Theme.live) }
            FlowButtons {
                if let n = p.next, p.added != true { Button(n.label) { adding = Adding(id: p.id, next: n) }.buttonStyle(SmallButtonStyle(primary: true)) }
                if run.kind == .premortem, let project = run.project { Button("Make it a risk") { store.addRisk(p.title, to: project, meetings: p.meetings) }.buttonStyle(SmallButtonStyle(primary: false)) }
                if run.kind == .themes {
                    Menu { ForEach(store.products) { x in Button(x.name) { store.addRisk(p.title, to: x.name, meetings: p.meetings) } } } label: { Text("Make it a risk…").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44) }
                }
                if run.kind == .audiences { Button("Copy") { Platform.pasteboardString = p.text; Platform.announce("Copied"); notice = "Copied the one for \((p.group ?? "them").lowercased())." }.buttonStyle(SmallButtonStyle(primary: true)) }
            }
        }
        .glassCard()
    }
}

/// What one part rests on: lines on the page open what was said, meetings open themselves.
private struct JobSources: View {
    let part: JobPart
    let project: String?
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var open = false
    @State private var said: ProjectStatus.Item?

    var body: some View {
        let page = project.flatMap { store.project(named: $0) }
        let lines = part.items.compactMap { id in page?.items.first { $0.id == id } }, met = part.meetings.compactMap { store.meeting($0) }
        if !lines.isEmpty || !met.isEmpty {
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { l in row(l.text, l.kind.single.capitalized + (l.sources.last.map { ", \($0.meetingTitle), \(ShelfView.day($0.date))" } ?? "")) { said = l } }
                    ForEach(met) { m in row(m.title, ShelfView.day(m.startedAt)) { push(.meeting(m.id)) } }
                }
            } label: { Text("What it rests on · \(lines.count + met.count)").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            .tint(Theme.accentText)
            .sheet(item: $said) { HeardContextSheet(item: $0, project: project ?? "").environmentObject(store).sheetStyle() }
        }
    }
    private func row(_ t: String, _ from: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(t).font(Theme.callout).foregroundStyle(Theme.ink); Text(from).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }.multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: New features

/// "Keep it?", once for each feature after two weeks.
struct KeepQuestion: View {
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        if let f = store.featureToAsk {
            DeskCard(title: "TWO WEEKS IN") {
                Text("Keep \u{201C}\(f.title)\u{201D}?").font(Theme.heading()).foregroundStyle(Theme.ink)
                Text(store.featureLine(f) + ".").font(Theme.callout).foregroundStyle(Theme.ink)
                FlowButtons {
                    Button("Keep it") { store.keepFeature(f) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Turn it off") { store.setFeature(f, false) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Ask me later") { store.keepFeature(f, later: true) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }
}

/// Settings, New features: a switch for each, how it's doing, and everything Jonas does by itself.
struct NewFeaturesView: View {
    @EnvironmentObject private var store: MeetingStore
    // Follow-ups and drums keep their switches on the device, so the page is drawn again after a tap.
    @State private var tick = 0

    var body: some View {
        Form {
            Section {
                ForEach(Feature.allCases) { f in
                    NavigationLink { FeatureView(feature: f).environmentObject(store) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.title)
                                let line = store.featureLine(f)
                                if !line.isEmpty { Text(line).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary) }
                            }
                            Spacer(minLength: 8)
                            Toggle(f.title, isOn: Binding(get: { store.isOn(f) }, set: { store.setFeature(f, $0); tick += 1 })).labelsHidden()
                        }
                    }
                }
            } footer: { Text("Everything added since version 0.18. Turning one off hides it and stops its AI calls. What it made is kept.") }
            Section {
                Toggle("Pause everything Jonas does by itself", isOn: Binding(get: { store.work.paused }, set: { store.setSwitch("pause", $0, label: $0 ? "Paused" : "No longer paused") }))
            } footer: { Text("Follow-ups, the first line of a meeting's brief, automatic briefs while recording, and Without asking.") }
            Section { Button("Turn all of these off") { store.turnAllOff(); tick += 1 }.foregroundStyle(Theme.accentText) }
        }
        .background { Text("\(tick)").hidden().accessibilityHidden(true) }
        .tint(Theme.switchOn)
        .scrollContentBackground(.hidden).screenBackground().font(Theme.body)
        .navigationTitle("New features").inlineTitle()
    }
}

struct FeatureView: View {
    let feature: Feature
    @EnvironmentObject private var store: MeetingStore
    @State private var tick = 0
    @State private var deleting = false

    var body: some View {
        Form {
            Section {
                Toggle(feature.title, isOn: Binding(get: { store.isOn(feature) }, set: { store.setFeature(feature, $0); tick += 1 }))
            } footer: { Text(feature.about + (store.work.mark("since:" + feature.rawValue).map { " Here since \(ShelfView.day($0.at))." } ?? "")) }
            if feature == .jobs {
                Section("Ready-made") { ForEach(JobKind.ready) { k in toggle(k.title, store.jobLine(k), k.key, true) } }
            }
            if feature == .alone {
                Section { ForEach(Did.Rule.allCases.filter { $0 != .calendar }, id: \.self) { r in toggle(r.title, "", r.key, r.usually) } }
                    .disabled(!store.isOn(.alone))
                Section { toggle(Did.Rule.calendar.title, "", Did.Rule.calendar.key, true) } footer: { Text("This one was already on before 0.22, so it has its own switch.") }
                did
            }
            if feature == .record {
                Section { Text("iPhone 15 Pro and later: Settings, Action Button, Controls, then Jonas. Or press and hold an empty spot in Control Center, tap Add a Control, and find Jonas.") }
            }
            numbers
            let said = store.saidOff(feature)
            if !said.isEmpty {
                Section("What you said was off") { ForEach(said) { t in Text((t.reasons + [t.note].compactMap { $0 }).joined(separator: ". ") + ", \(ShelfView.day(t.at))") } }
            }
            let n = store.madeCount(feature)
            if n > 0 {
                Section { Button("Delete what it made (\(n))", role: .destructive) { deleting = true } } footer: { Text("Kept if you only turn it off. You can undo deleting.") }
            }
        }
        .background { Text("\(tick)").hidden().accessibilityHidden(true) }
        .tint(Theme.switchOn)
        .scrollContentBackground(.hidden).screenBackground().font(Theme.body)
        .navigationTitle(feature.title).inlineTitle()
        .confirmationDialog("Delete everything it made?", isPresented: $deleting, titleVisibility: .visible) { Button("Delete", role: .destructive) { store.deleteMade(feature) } }
    }

    private func toggle(_ title: String, _ line: String, _ key: String, _ usually: Bool) -> some View {
        Toggle(isOn: Binding(get: { store.work.isOn(key, usually: usually) }, set: { store.setSwitch(key, $0, label: "\(title): \($0 ? "on" : "off")") })) {
            VStack(alignment: .leading, spacing: 2) { Text(title); if !line.isEmpty { Text(line).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary) } }
        }
    }

    @ViewBuilder private var numbers: some View {
        let t = store.work.total(feature.keys), line = store.featureLine(feature)
        if !line.isEmpty || t.calls > 0 {
            Section {
                if !line.isEmpty { Text(line) }
                if t.calls > 0 { LabeledContent("AI calls it made") { Text("\(t.calls)").foregroundStyle(Theme.inkSecondary) } }
            }
        }
    }

    @ViewBuilder private var did: some View {
        let list = store.work.did.sorted { $0.at > $1.at }
        if !list.isEmpty {
            Section("Done without asking") {
                ForEach(list.prefix(50)) { d in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) { Text(d.title); Text("\(d.detail), \(ShelfView.day(d.at))").font(Theme.subheadline).foregroundStyle(Theme.inkSecondary) }
                        Spacer(minLength: 8)
                        if d.undoneAt != nil { Text("Undone").foregroundStyle(Theme.inkSecondary) }
                        else { Button("Undo") { store.undoDid(d) }.foregroundStyle(Theme.accentText).buttonStyle(.borderless).accessibilityLabel("Undo: \(d.title)") }
                    }
                }
                let left = list.filter { $0.undoneAt == nil }.count
                if left > 1 { Button("Undo all \(left)") { store.undoAllDid() }.foregroundStyle(Theme.accentText) }
            }
        }
    }
}
