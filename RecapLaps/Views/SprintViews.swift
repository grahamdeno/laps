import SwiftUI
import UniformTypeIdentifiers

/// End of sprint: a report for each project, all with the same sections (0.46, drawing 30 approved 2026-12-28).
struct SprintDesk: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = SprintWriter.shared
    /// The report on screen, by project.
    @State private var open: String? = Demo.isOn && Demo.screen == "p-sprint-report" ? "Orion" : nil
    /// An earlier sprint, when one is chosen.
    @State private var other: String?
    @State private var importing = false
    @State private var note: String?
    @State private var copied = false
    @State private var first = Date()
    @State private var weeks = 3

    private var sprint: SprintList? { other.flatMap { id in store.allSprints().first { $0.id == id } } ?? store.currentSprint() }

    var body: some View {
        Group {
            if store.sprintSetup.firstDay == nil { begin } else if let s = sprint {
                if let p = open {
                    Button { open = nil } label: { Label("All the reports", systemImage: "chevron.left") }.buttonStyle(SmallButtonStyle(primary: false))
                    SprintReportView(project: p, sprint: s, wide: wide)
                } else { all(s) }
            }
        }
        .onAppear { store.noteSprint(); if let s = sprint { _ = store.closeSprint(s) } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .commaSeparatedText, .plainText, .data]) { r in
            note = store.importJira(from: r)
            store.noteSprint()
            if let s = sprint { _ = store.closeSprint(s) }
        }
    }

    // MARK: Set once

    private var begin: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("When does your sprint start?").font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("The first day of any sprint, this one or an earlier one. I count the rest from it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            when
            Button("Use these") { store.setSprint("Your sprints") { $0.firstDay = first; $0.weeks = weeks }; store.noteSprint() }.buttonStyle(SmallButtonStyle(primary: true))
        }
        .frame(maxWidth: 620, alignment: .leading).glassCard()
    }

    @ViewBuilder private var when: some View {
        DatePicker("First day", selection: $first, displayedComponents: .date).font(Theme.Pic.plain).frame(minHeight: 44)
        Stepper(value: $weeks, in: 1...8) { Text(weeks == 1 ? "1 week long" : "\(weeks) weeks long").font(Theme.Pic.plain).foregroundStyle(Theme.ink) }.frame(minHeight: 44)
    }

    // MARK: All of them

    @ViewBuilder private func all(_ s: SprintList) -> some View {
        let projects = store.sprintProjects(s)
        Text("One report for each project, in your order. They all use the same sections.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        if wide {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) { list(s, projects); fresh(s); SprintAudience() }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) { SprintSections(); dates }.frame(maxWidth: .infinity)
            }
        } else { list(s, projects); fresh(s); SprintSections(); SprintAudience(); dates }
    }

    private func list(_ s: SprintList, _ projects: [String]) -> some View {
        let made = projects.compactMap { writer.report(s.id, $0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                PicLabel("\(s.name.uppercased()), \(SprintReport.days(s).uppercased())")
                Spacer(minLength: 0)
                choose(s)
            }
            if s.planned == nil, SprintCalendar.isStarting(s.start, now: Date()), !projects.isEmpty {
                Text("Keep its starting list now, so the reports can say what was planned.").font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Button("Keep the starting list") { store.keepSprint() }.buttonStyle(SmallButtonStyle(primary: true))
            } else if s.planned == nil, !projects.isEmpty {
                Text("No list was kept when this sprint began, so its reports say what finished, not what was planned.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            if projects.isEmpty { Text(store.jira.isEmpty ? "Bring in Jira first." : "No tickets in this sprint. Choose what Jira calls it.").font(Theme.Pic.plain).foregroundStyle(Theme.ink) }
            VStack(spacing: 9) {
                ForEach(Array(projects.enumerated()), id: \.element) { i, p in
                    Button { open = p } label: {
                        PicRow(title: p, detail: detail(s, p), first: i == 0) {
                            Text("\(i + 1)").font(Theme.Pic.text).foregroundStyle(Theme.link).frame(width: 24)
                        } end: {
                            if writer.working == p { ProgressView() } else { Image(systemName: "chevron.right").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let p = writer.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            if !projects.isEmpty {
                FlowButtons {
                    if made.count < projects.count {
                        let left = projects.filter { writer.report(s.id, $0) == nil }
                        Button(left.count == 1 ? "Draft it" : made.isEmpty ? "Draft all \(left.count)" : "Draft the other \(left.count)") { Task { await writer.write(left, in: s, store: store) } }
                            .buttonStyle(SmallButtonStyle(primary: true)).disabled(writer.working != nil)
                    }
                    if !made.isEmpty {
                        Button(copied ? "Copied" : made.count == 1 ? "Copy it" : "Copy all \(made.count)") {
                            Platform.pasteboardString = made.map { $0.text(store.sprintSetup, store.sprintCounts(s, $0.project), sprint: s) }.joined(separator: "\n\n")
                            copied = true
                            Platform.announce("Copied")
                        }
                        .buttonStyle(SmallButtonStyle(primary: made.count == projects.count))
                        SprintWord.button(made, s, store)
                    }
                }
                Text("Drafting is one AI call for each project: its tickets, your plan and what the meetings said.").font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func detail(_ s: SprintList, _ p: String) -> String {
        let c = store.sprintCounts(s, p)
        if let r = writer.report(s.id, p) { return r.line(c) }
        return c.known ? "\(c.finished.count) of \(c.planned.count) done. Not drafted yet" : "\(c.finished.count) finished, \(c.carried.count) open. Not drafted yet"
    }

    /// Another sprint, or another name for this one.
    private func choose(_ s: SprintList) -> some View {
        let names = Array(Set(store.jira.items.compactMap(\.sprint))).sorted(), every = store.allSprints()
        return Menu {
            if every.count > 1 { Section("Another sprint") { ForEach(every) { x in Button("\(x.name), \(SprintReport.days(x))") { other = x.id; copied = false } } } }
            if s.closedAt == nil, !names.isEmpty {
                Section("What Jira calls it") {
                    ForEach(names, id: \.self) { n in
                        Toggle(n, isOn: Binding(get: { s.names.contains(n) }, set: { on in
                            var x = s
                            if on { x.names.append(n) } else { x.names.removeAll { $0 == n } }
                            x.name = x.names.isEmpty ? "This sprint" : SprintCalendar.name(x.names)
                            if x.planned != nil { x.planned = SprintCalendar.tickets(store.jira.items, names: x.names) }
                            store.saveSprint(x, "Which sprint this is")
                        }))
                    }
                }
            }
        } label: { Text("Change").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }
        .accessibilityLabel("Change the sprint")
    }

    /// How old the export is, and a new one.
    private func fresh(_ s: SprintList) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("JIRA")
            Text(store.jira.importedAt.map { "As of your export from \(JiraReview.day($0))" } ?? "Nothing brought in yet").font(Theme.Pic.plain).foregroundStyle(Theme.ink)
            if s.closedAt != nil, !SprintCalendar.isEnding(s.end, now: Date()) { Text("This sprint\u{2019}s end is kept, so later work doesn\u{2019}t change its report.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            Button("Bring in a newer export") { importing = true }.buttonStyle(SmallButtonStyle(primary: false))
            if let note { Text(note).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private var dates: some View {
        VStack(alignment: .leading, spacing: 8) {
            PicLabel("YOUR SPRINTS")
            when
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        .onAppear { first = store.sprintSetup.firstDay ?? first; weeks = store.sprintSetup.weeks }
        .onChange(of: first) { _, d in if d != store.sprintSetup.firstDay { store.setSprint("When sprints start") { $0.firstDay = d } } }
        .onChange(of: weeks) { _, n in if n != store.sprintSetup.weeks { store.setSprint("How long a sprint is") { $0.weeks = n } } }
    }
}

/// The sections, once for every project.
private struct SprintSections: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var words = ""

    var body: some View {
        let list = store.sprintSetup.sections
        VStack(alignment: .leading, spacing: 6) {
            PicLabel("YOUR SECTIONS, FOR EVERY PROJECT")
            ForEach(Array(list.enumerated()), id: \.element.id) { i, x in row(x, i, list) }
            HStack(spacing: 8) {
                TextField("Add a section, such as costs", text: $words).textFieldStyle(.plain).font(Theme.Pic.plain).submitLabel(.done).onSubmit(add)
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                Button("Add", action: add).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().disabled(words.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func toggle(_ x: SprintSetup.Section) {
        store.setSprint(x.on ? "Left out \(x.title)" : "Added \(x.title)") { (s: inout SprintSetup) in
            if let n = s.sections.firstIndex(where: { $0.id == x.id }) { s.sections[n].on.toggle() }
        }
    }
    private func remove(_ x: SprintSetup.Section) { store.setSprint("Removed \(x.title)") { (s: inout SprintSetup) in s.sections.removeAll { $0.id == x.id } } }

    @ViewBuilder private func row(_ x: SprintSetup.Section, _ i: Int, _ list: [SprintSetup.Section]) -> some View {
        if i > 0 { Divider() }
        HStack(spacing: 8) {
            Button { toggle(x) } label: { mark(x) }.buttonStyle(.plain).accessibilityAddTraits(x.on ? .isSelected : [])
            Menu {
                if i > 0 { Button("Move up") { move(x.id, to: i - 1) } }
                if i < list.count - 1 { Button("Move down") { move(x.id, to: i + 1) } }
                if x.part == nil { Button("Remove", role: .destructive) { remove(x) } }
            } label: { Image(systemName: "line.3.horizontal").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .foregroundStyle(Theme.inkSecondary).accessibilityLabel("Move \(x.title)")
        }
        .draggable(x.id)
        .dropDestination(for: String.self) { (ids: [String], _: CGPoint) -> Bool in
            guard let id = ids.first, list.contains(where: { $0.id == id }) else { return false }
            move(id, to: i)
            return true
        }
    }

    private func mark(_ x: SprintSetup.Section) -> some View {
        HStack(spacing: 12) {
            Image(systemName: x.on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(x.on ? Theme.accentText : Theme.inkSecondary)
            Text(x.title).font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }

    private func move(_ id: String, to n: Int) {
        store.setSprint("Moved a section") { s in
            guard let i = s.sections.firstIndex(where: { $0.id == id }), i != n else { return }
            let x = s.sections.remove(at: i)
            s.sections.insert(x, at: min(max(0, n), s.sections.count))
        }
    }
    private func add() {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.setSprint("Added \(t)") { $0.sections.append(.init(id: "own-" + String(UUID().uuidString.prefix(8)), title: t.prefix(1).uppercased() + t.dropFirst(), on: true)) }
        words = ""
    }
}

private struct SprintAudience: View {
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        let leaders = store.sprintSetup.forLeaders
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("WRITTEN FOR")
            FlowButtons {
                Button("Leaders") { store.setSprint("Written for leaders") { $0.forLeaders = true } }.buttonStyle(SmallButtonStyle(primary: leaders)).accessibilityAddTraits(leaders ? .isSelected : [])
                Button("The team") { store.setSprint("Written for the team") { $0.forLeaders = false } }.buttonStyle(SmallButtonStyle(primary: !leaders)).accessibilityAddTraits(leaders ? [] : .isSelected)
            }
            Text(leaders ? "Short, plain words, no ticket numbers." : "Ticket numbers, and more detail.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }
}

/// One project's report. Any line can be changed.
private struct SprintReportView: View {
    let project: String
    let sprint: SprintList
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = SprintWriter.shared
    @State private var editing: UUID?
    @State private var words = ""
    @State private var said = ""
    @State private var copied = false

    var body: some View {
        let c = store.sprintCounts(sprint, project)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(sprint.name), \(SprintReport.days(sprint))").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text("\(project), end of sprint").font(Theme.Pic.big).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            if writer.working == project {
                HStack(spacing: 12) { ProgressView(); Text("Reading the sprint").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }.frame(maxWidth: .infinity, minHeight: 80, alignment: .leading).glassCard()
            } else if let r = writer.report(sprint.id, project) { report(r, c) } else {
                numbers(c)
                Button("Draft it") { Task { await writer.write([project], in: sprint, store: store) } }.buttonStyle(SmallButtonStyle(primary: true)).disabled(writer.working != nil)
            }
            if let p = writer.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private func report(_ r: SprintReport, _ c: SprintList.Counts) -> some View {
        let on = store.sprintSetup.on
        if wide {
            let half = (on.count + 1) / 2
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) { ForEach(on.prefix(half)) { section($0, r, c) } }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) { questions(r); ForEach(on.dropFirst(half)) { section($0, r, c) }; send(r, c) }.frame(maxWidth: .infinity)
            }
        } else {
            questions(r)
            ForEach(on) { section($0, r, c) }
            send(r, c)
        }
    }

    @ViewBuilder private func section(_ s: SprintSetup.Section, _ r: SprintReport, _ c: SprintList.Counts) -> some View {
        switch s.part {
        case .goal?:
            VStack(alignment: .leading, spacing: 5) {
                PicLabel(s.title.uppercased())
                Text(r.goal.isEmpty ? "No goal was found" : r.goal).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if !r.serves.isEmpty { Text("Serves \(r.serves)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                Divider().padding(.vertical, 3)
                Menu {
                    ForEach([SprintReport.Met.met, .mostly, .not], id: \.self) { m in Button(m.words) { var n = r; n.met = m; writer.put(n) } }
                } label: { HStack(spacing: 6) { Text(r.met.words).font(Theme.Pic.text); Image(systemName: "chevron.up.chevron.down").font(Theme.caption) }.foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("\(r.met.words). Change it")
                if !r.metWhy.isEmpty { Text(r.metWhy).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        case .numbers?: numbers(c)
        default:
            let lines = r.sections.first { $0.id == s.id }?.lines ?? []
            VStack(alignment: .leading, spacing: 8) {
                PicLabel(s.title.uppercased())
                if lines.isEmpty { Text("Nothing heard").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }
                ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Divider() }
                    line(l, s, r)
                }
                if editing == nil { Button("Add a line") { words = ""; let n = SprintReport.Line(text: "", mine: true); set(r, s) { $0.append(n) }; editing = n.id }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }

    @ViewBuilder private func line(_ l: SprintReport.Line, _ s: SprintSetup.Section, _ r: SprintReport) -> some View {
        if editing == l.id {
            VStack(alignment: .leading, spacing: 8) {
                TextField("What it should say", text: $words, axis: .vertical).lineLimit(1...5).textFieldStyle(.plain).font(Theme.Pic.plain)
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 48)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                FlowButtons {
                    Button("Use it") {
                        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
                        set(r, s) { list in if let i = list.firstIndex(where: { $0.id == l.id }) { if t.isEmpty { list.remove(at: i) } else { list[i].text = t; list[i].mine = true } } }
                        editing = nil
                    }
                    .buttonStyle(SmallButtonStyle(primary: true, compact: true))
                    Button("Cancel") { if l.text.isEmpty { set(r, s) { $0.removeAll { $0.id == l.id } } }; editing = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    if !l.text.isEmpty { Button("Take it out") { set(r, s) { $0.removeAll { $0.id == l.id } }; editing = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                }
            }
        } else {
            Button { words = l.text; editing = l.id } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if !l.note.isEmpty || l.mine { Text([l.note, l.mine ? "Your words" : ""].filter { !$0.isEmpty }.joined(separator: ". ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Changes this line")
        }
    }

    private func set(_ r: SprintReport, _ s: SprintSetup.Section, _ change: (inout [SprintReport.Line]) -> Void) {
        var n = r
        if !n.sections.contains(where: { $0.id == s.id }) { n.sections.append(.init(id: s.id, title: s.title, lines: [])) }
        if let i = n.sections.firstIndex(where: { $0.id == s.id }) { change(&n.sections[i].lines) }
        copied = false
        writer.put(n)
    }

    private func numbers(_ c: SprintList.Counts) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("PLANNED AND DONE")
            HStack(alignment: .top, spacing: 12) {
                ForEach(SprintReport.numbers(c), id: \.words) { x in
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(x.n)").font(Theme.Pic.big).foregroundStyle(x.words == "carried over" && x.n > 0 ? Theme.warning : Theme.ink)
                        Text(x.words).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private func questions(_ r: SprintReport) -> some View {
        if let q = r.questions.first {
            VStack(alignment: .leading, spacing: 8) {
                PicLabel(r.questions.count == 1 ? "I COULDN\u{2019}T TELL. YOU CAN" : "I COULDN\u{2019}T TELL. YOU CAN, 1 OF \(r.questions.count)")
                Text(q.text).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if !q.why.isEmpty { Text(q.why).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                FlowButtons {
                    ForEach(q.answers, id: \.self) { a in Button(a.label) { answer(r, q, a) }.buttonStyle(SmallButtonStyle(primary: a == q.answers.first, compact: true)) }
                    Button("Leave it out") { answer(r, q, nil) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }

    private func answer(_ r: SprintReport, _ q: SprintReport.Question, _ a: SprintReport.Answer?) {
        var n = r
        n.questions.removeAll { $0.id == q.id }
        if let a, !a.line.isEmpty {
            let to = n.sections.firstIndex { $0.id == SprintSetup.Part.new.rawValue } ?? n.sections.indices.first
            if let to { n.sections[to].lines.append(.init(text: a.line, mine: true)) } else { n.metWhy = [n.metWhy, a.line].filter { !$0.isEmpty }.joined(separator: " ") }
        }
        copied = false
        writer.put(n)
    }

    private func send(_ r: SprintReport, _ c: SprintList.Counts) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowButtons {
                Button(copied ? "Copied" : "Copy it") { Platform.pasteboardString = r.text(store.sprintSetup, c, sprint: sprint); copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: true))
                SprintWord.button([r], sprint, store)
                ShareLink(item: r.text(store.sprintSetup, c, sprint: sprint)) { Text("Share") }.buttonStyle(SmallButtonStyle(primary: false))
            }
            Text("Tap any line to change it. Your wording stays when I update the rest.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            TextField("Say what to change, such as make it shorter", text: $said, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).submitLabel(.send).returnSends($said, again)
                .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            Button("Write it again", action: again).buttonStyle(SmallButtonStyle(primary: false)).disabled(writer.working != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func again() {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        said = ""
        copied = false
        Task { await writer.write([project], in: sprint, store: store, change: t) }
    }
}

/// The reports as a Word file, made when it's shared.
struct SprintWord: Transferable {
    let name: String
    let pages: [(title: String, under: String, parts: [(head: String, lines: [String])])]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "docx") ?? .data) { w in
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sprint-reports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let u = dir.appendingPathComponent(w.name + ".docx")
            try WordFile.make(w.pages).write(to: u, options: .atomic)
            return SentTransferredFile(u)
        }
    }

    @MainActor static func button(_ list: [SprintReport], _ s: SprintList, _ store: MeetingStore) -> some View {
        let setup = store.sprintSetup
        let pages = list.map { r in (title: "\(r.project), end of sprint", under: "\(s.name), \(SprintReport.days(s))", parts: r.parts(setup, store.sprintCounts(s, r.project))) }
        let name = (list.count == 1 ? list[0].project + " " : "") + s.name + " report" + (list.count == 1 ? "" : "s")
        let w = SprintWord(name: name.filter { $0.isLetter || $0.isNumber || " -_.".contains($0) }, pages: pages)
        return ShareLink(item: w, preview: SharePreview(w.name)) { Text("Word") }.buttonStyle(SmallButtonStyle(primary: false))
    }
}
