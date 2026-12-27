import SwiftUI
import UniformTypeIdentifiers

// Jira (0.15, approved 2026-12-25): what's wrong first, then the plan at full width, a short list of what to fix, or
// everything. Importing, the export query and Send to Jira are in the … menu.

struct JiraPlanView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    var initialProject = ""
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat
    @AppStorage("jiraPart") private var part = Part.plan.rawValue
    @State private var project = ""
    @State private var importing = false
    @State private var note: String?
    @State private var adding = false
    @State private var typed = ""

    enum Part: String, CaseIterable { case plan, fix, all }

    var body: some View {
        let b = store.jira
        let heard = store.jiraHeardDates()
        let fixes = JiraPlan.fixes(b, project: project, heard: heard)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                head(b)
                if let note { Text(note).font(Theme.callout).foregroundStyle(Theme.ink).glassCard() }
                if store.isOn(.piplan), b.isEmpty { Button { push(.piPlan) } label: { PlaceRow(title: "Your PI plan", detail: "What the teams committed to, from a picture or words", symbol: "flag.checkered") }.buttonStyle(.plain) }
                if b.isEmpty { empty } else {
                    JiraProofCard(push: push)
                    JiraReviewRow(push: push)
                    if store.isOn(.triage) { Button { push(.triage) } label: { PlaceRow(title: "Triage", detail: "New and older items, each with a suggested priority", symbol: "arrow.up.arrow.down") }.buttonStyle(.plain) }
                    if store.isOn(.piplan) { Button { push(.piPlan) } label: { PlaceRow(title: "Your PI plan", detail: store.triage.plan().map(\.words) ?? "What the teams committed to, from a picture or words", symbol: "flag.checkered") }.buttonStyle(.plain) }
                    Text(JiraPlan.words(fixes, dated: JiraMilestones.dated(b.items, project: project).filter { !$0.isDone }.count, project: project))
                        .font(Theme.body).foregroundStyle(Theme.ink)
                    Picker("Show", selection: $part) {
                        Text(wide ? "Roadmap" : "Coming up").tag(Part.plan.rawValue)
                        Text(fixes.isEmpty ? "To fix" : "To fix, \(fixes.count)").tag(Part.fix.rawValue)
                        Text("All items").tag(Part.all.rawValue)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 460)
                    switch Part(rawValue: part) ?? .plan {
                    case .plan: JiraRoad(project: project, wide: wide, heard: heard, push: push)
                    case .fix: JiraFixes(project: project, fixes: fixes, push: push)
                    case .all:
                        JiraSinceLast(book: b)
                        JiraInitiatives(project: project, push: push)
                        DeskCard(title: "HOW COMPLETE IT IS") { JiraHealth(book: b, project: project) }
                    }
                    Text(imported(b))
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Jira")
        .onAppear {
            chat.focus = nil
            if project.isEmpty { project = initialProject.isEmpty ? (b.projects.first ?? "") : initialProject }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .commaSeparatedText, .plainText, .data]) { result in
            if let n = store.importJira(from: result) { note = n }
            if project.isEmpty { project = store.jira.projects.first ?? "" }
        }
        .alert("Project with no items yet", isPresented: $adding) {
            TextField("Jira project key", text: $typed)
            Button("Add") { store.jiraSetEmptyProjects(store.jira.emptyProjects + [typed]); typed = "" }
            Button("Cancel", role: .cancel) { typed = "" }
        } message: { Text("The app suggests a starting structure for it.") }
    }

    private func imported(_ b: JiraBook) -> String {
        guard let at = b.importedAt else { return "" }
        let n = b.items.filter { !$0.proposed }.count
        let when: String = at.formatted(.relative(presentation: .named))
        return "\(n) items, imported \(when)" + (b.source.map { " from \($0)." } ?? ".")
    }

    private func head(_ b: JiraBook) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                deskTitle("Jira")
                Spacer(minLength: 8)
                if !b.isEmpty {
                    Button { chat.focus = nil; chat.visible = true } label: { Text("Talk it through") }.buttonStyle(SmallButtonStyle(primary: false))
                }
                Menu {
                    Button { importing = true } label: { Label("Import an export", systemImage: "square.and.arrow.down") }
                    Button { push(.jiraSend) } label: { Label("Send to Jira, \(b.changes.count)", systemImage: "square.and.arrow.up") }.disabled(b.changes.isEmpty)
                    Button { Platform.pasteboardString = JiraExport.jql(b.projects); note = "Copied. Paste it into Jira's search, then export." } label: { Label("Copy the export query", systemImage: "doc.on.doc") }
                    Button { adding = true } label: { Label("A project with no items yet", systemImage: "plus") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(Theme.iconLarge).foregroundStyle(Theme.accentText).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More for Jira")
            }
            if b.projects.count > 1 {
                FlowButtons {
                    ForEach(b.projects, id: \.self) { p in
                        Button(p) { project = p }.buttonStyle(SmallButtonStyle(primary: p == project)).accessibilityAddTraits(p == project ? .isSelected : [])
                    }
                }
            }
            if !b.changes.isEmpty {
                Button { push(.jiraSend) } label: { PlaceRow(title: "Ready to send to Jira", detail: "Changes you agreed to, as files to import", symbol: "square.and.arrow.up", count: b.changes.count) }.buttonStyle(.plain)
            }
        }
    }

    private var empty: some View {
        DeskCard(title: "HOW TO EXPORT") {
            Text("In Jira, search with this query, then Export, Word or Export, CSV (All fields).").font(Theme.callout).foregroundStyle(Theme.ink)
            Text(JiraExport.jql([])).font(Theme.caption).foregroundStyle(Theme.inkSecondary).textSelection(.enabled)
            Text("Put your project keys in place of KEY1, KEY2. Nothing is sent anywhere by importing.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            FlowButtons {
                Button("Import an export") { importing = true }.buttonStyle(SmallButtonStyle(primary: true))
                Button("A project with no items yet") { adding = true }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
    }
}

// MARK: The plan

/// One row per initiative over five months. Dates too close to draw apart are one point with a number; tap it for what's there. iPhone and
/// the largest text sizes get the dates as a list.
struct JiraRoad: View {
    let project: String
    let wide: Bool
    let heard: [String: Date]
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: String?

    private static let names: CGFloat = 200
    private static let tall: CGFloat = 70

    var body: some View {
        if !wide || typeSize.isAccessibilitySize {
            JiraMilestonesCard(project: project, push: push)
        } else { drawn }
    }

    @ViewBuilder private var drawn: some View {
        let road = JiraPlan.road(store.jira, project: project, heard: heard)
        DeskCard {
            if road.lanes.isEmpty {
                Text("No dates in the next five months.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            } else {
                months(road)
                ForEach(road.lanes) { row($0, road) }
                legend.padding(.top, 6)
            }
            if road.beyond > 0 { Text("\(road.beyond) more after \(road.end.addingTimeInterval(-86_400).formatted(.dateTime.month(.wide))).").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        .onChange(of: project) { _, _ in picked = nil }
        if let m = road.lanes.flatMap(\.marks).first(where: { $0.id == picked }) { chosen(m) }
        if !road.undated.isEmpty {
            DeskCard(title: "NO DATES YET · \(road.undated.count)") {
                FlowButtons { ForEach(road.undated.prefix(16)) { i in Button(i.summary) { push(.jiraItem(i.key)) }.buttonStyle(SmallButtonStyle(primary: false)) } }
            }
        }
    }

    private func months(_ road: JiraPlan.Road) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - Self.names)
            ForEach(road.months, id: \.self) { m in
                Text(m.formatted(.dateTime.month(.abbreviated))).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                    .offset(x: Self.names + w * road.place(m), y: 2)
            }
            Text("Now").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Theme.accent)).position(x: Self.names + w * road.place(Date()), y: 32)
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }

    private func row(_ lane: JiraPlan.Lane, _ road: JiraPlan.Road) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - Self.names)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.hairline).frame(width: w, height: 2).offset(x: Self.names, y: Self.tall / 2 - 1)
                Rectangle().fill(Theme.line).frame(width: 2, height: Self.tall).offset(x: Self.names + w * road.place(Date()) - 1)
                laneName(lane).frame(width: Self.names - 14, height: Self.tall, alignment: .leading)
                ForEach(Array(lane.marks.enumerated()), id: \.element.id) { i, m in
                    let x = w * road.place(m.date)
                    let next = i + 1 < lane.marks.count ? w * road.place(lane.marks[i + 1].date) - 18 : w
                    mark(m, room: next - x - 22).offset(x: Self.names + x - 22, y: Self.tall / 2 - 22)
                }
            }
        }
        .frame(height: Self.tall)
    }

    @ViewBuilder private func laneName(_ l: JiraPlan.Lane) -> some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(l.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
            if l.total > 0 { Text("\(l.done) of \(l.total) done").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        if let k = l.key { Button { push(.jiraItem(k)) } label: { words.frame(minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) } else { words }
    }

    private func mark(_ m: JiraPlan.Mark, room: CGFloat) -> some View {
        Button {
            if m.items.count == 1, let i = m.items.first { push(.jiraItem(i.key)) } else { picked = picked == m.id ? nil : m.id }
        } label: {
            HStack(spacing: 0) {
                point(m).frame(width: 44, height: 44)
                if room > 74 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(m.title()).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(day(m)).font(Theme.caption2).foregroundStyle(m.late || m.check ? Theme.warning : Theme.inkSecondary)
                    }
                    .lineLimit(1)
                    .frame(width: room - 4, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(m.items.map(\.summary).joined(separator: "\n"))
        .accessibilityLabel("\(m.title()), \(m.date.formatted(date: .abbreviated, time: .omitted))\(m.late ? ", late" : "")\(m.check ? ", check the date" : "")")
        .accessibilityHint(m.items.count == 1 ? "Opens it" : "Shows all \(m.items.count)")
        .accessibilityAddTraits(picked == m.id ? .isSelected : [])
    }

    private func day(_ m: JiraPlan.Mark) -> String {
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        guard !m.sameDay, let last = m.items.last?.targetEnd else { return m.date.formatted(f) }
        return "\(m.date.formatted(f)) to \(last.formatted(f))"
    }

    /// Filled: coming. Filled in the warning colour: late. Outlined: the date needs a look. The words beside it and the label say it too.
    private func point(_ m: JiraPlan.Mark) -> some View {
        let many = m.items.count > 1, side: CGFloat = many ? 24 : 15
        let hollow = m.check && !m.late
        return ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.small / 3, style: .continuous).fill(hollow ? Theme.surface : m.late ? Theme.warning : Theme.accent)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small / 3, style: .continuous).strokeBorder(m.late || m.check ? Theme.warning : Theme.line, lineWidth: picked == m.id ? 4 : 2))
                .frame(width: side, height: side).rotationEffect(.degrees(45))
            if many { Text("\(m.items.count)").font(Theme.caption.weight(.bold)).foregroundStyle(hollow ? Theme.ink : m.late ? Theme.surface : Theme.onAccent) }
        }
    }

    private var legend: some View {
        FlowButtons {
            key(Theme.accent, Theme.line, "Coming")
            key(Theme.warning, Theme.warning, "Late")
            key(Theme.surface, Theme.warning, "Check the date")
            Text("A number is several together. Tap it to see them.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .accessibilityHidden(true)
    }

    private func key(_ fill: Color, _ edge: Color, _ t: String) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(fill).overlay(Rectangle().strokeBorder(edge, lineWidth: 1.5)).frame(width: 10, height: 10).rotationEffect(.degrees(45))
            Text(t).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .padding(.trailing, 10)
    }

    private func chosen(_ m: JiraPlan.Mark) -> some View {
        DeskCard(title: m.title().uppercased(), trailing: AnyView(
            Button("Close") { picked = nil }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44))) {
            ForEach(m.items) { JiraLine(item: $0, push: push) }
        }
    }
}

/// One Jira item as a line: what it is, its key, who has it and when.
struct JiraLine: View {
    let item: JiraItem
    let push: (DeskRoute) -> Void

    private var about: String {
        var parts: [String] = item.status.isEmpty ? [] : [item.status]
        parts.append(item.assignee ?? "No owner")
        if let d = item.targetEnd { parts.append(d.formatted(.dateTime.month(.abbreviated).day())) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Button { push(.jiraItem(item.key)) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.summary).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    (item.keyText + Text(", " + about))
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: To fix

struct JiraFixes: View {
    let project: String
    let fixes: [JiraPlan.Fix]
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat
    @State private var open: String?
    @State private var file: URL?

    var body: some View {
        if fixes.isEmpty {
            Text("Nothing to fix in \(project).").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
        } else {
            DeskCard(title: "TO FIX IN JIRA") {
                ForEach(fixes) { f in
                    if f.id != fixes.first?.id { Divider().overlay(Theme.hairline) }
                    fix(f)
                }
            }
            if fixes.contains(where: \.serious) {
                if let file {
                    ShareLink(item: file) { Label("Share the fix list", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                } else {
                    Button { file = store.jiraFixList(project) } label: { Text("Make the fix list").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                        .accessibilityHint("A spreadsheet of every date to correct, with a suggestion for each")
                }
            }
        }
        // The ranked advice, under what to fix (0.15).
        JiraAdviceCard(push: push, openJira: nil)
            .onChange(of: store.jira.items) { _, _ in file = nil }
            .onChange(of: project) { _, _ in file = nil; open = nil }
    }

    @ViewBuilder private func fix(_ f: JiraPlan.Fix) -> some View {
        Button { open = open == f.id ? nil : f.id } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(f.detail).font(Theme.caption).foregroundStyle(f.serious ? Theme.warning : Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Image(systemName: open == f.id ? "chevron.up" : "chevron.down").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open == f.id ? "Open" : "Closed")
        if open == f.id {
            if let q = JiraPlan.ask(f, project: project) {
                Button(f.kind == .loose ? "Suggest where they go" : "Draft them") { chat.focus = nil; chat.visible = true; chat.send(q, store: store) }
                    .buttonStyle(SmallButtonStyle(primary: true)).disabled(chat.busy)
                    .accessibilityHint("Asks the AI in Talk it through. Nothing changes until you say so.")
            }
            ForEach(f.keys.compactMap { store.jira.item($0) }.prefix(30)) { JiraLine(item: $0, push: push) }
            if f.keys.count > 30 { Text("\(f.keys.count - 30) more in All items.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }
}
