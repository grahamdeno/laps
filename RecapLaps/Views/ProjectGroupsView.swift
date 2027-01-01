import SwiftUI

// A project in groups (0.75, drawing 87, approved 2026-12-31). iPad and Mac open a group in place, so the conversation beside the page is never covered; iPhone opens it as a page with the bar under it.

struct ProjectGroups: View {
    let page: ProjectStatus
    let map: ProjectMap
    let wide: Bool
    let push: (DeskRoute) -> Void
    /// The project's sentence is already above it.
    var bare = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = GroupWriter.shared
    @State private var open: UUID?

    var body: some View {
        let things = store.groupThings(page), shown = map.groups.filter { g in g.refs.contains { things[$0] != nil } }
        let loose = things.keys.filter { map.group(of: $0) == nil && !$0.hasPrefix("jira:") && things[$0]?.kind != .decision }.count
        VStack(alignment: .leading, spacing: 14) {
            if !bare, !map.lead.isEmpty { Text(store.named(map.lead)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { n, g in
                    if n > 0, open != g.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    VStack(alignment: .leading, spacing: 0) {
                        Button { if wide { withAnimation(.easeOut(duration: 0.2)) { open = open == g.id ? nil : g.id } } else { push(.projectGroup(page.name, g.id)) } } label: { head(g, things) }
                            .buttonStyle(.plain).accessibilityHint(wide ? "Opens it here" : "Opens it").accessibilityValue(wide ? (open == g.id ? "Open" : "Folded") : "")
                        if wide, open == g.id { GroupBody(group: g, project: page.name, wide: true, push: push).padding(.bottom, 14) }
                    }
                    .padding(.horizontal, 16)
                    .background { if open == g.id { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }
                    .padding(.horizontal, -16)
                }
            }
            .glassCard()
            if loose > 0 {
                HStack(spacing: 10) {
                    Text(loose == 1 ? "1 newer thing isn\u{2019}t in a group yet." : "\(loose) things aren\u{2019}t in a group yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    if writer.writing == page.id { ProgressView().controlSize(.small) } else { WordButton("Sort them") { Task { await writer.write(page.name, store) } } }
                }
            }
            if let p = writer.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func head(_ g: ProjectGroup, _ things: [String: GroupThing]) -> some View {
        let warn = GroupState.needsLook(g, things)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if warn { Pic(.warn, 16, color: Theme.warning) }
                    Text(g.name).font(Theme.Pic.text)
                }
                GroupBlocks(group: g, things: things).padding(.vertical, 2)
                Text(store.named(GroupState.line(g, things))).font(Theme.Pic.plain)
            }
            .foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: wide ? (open == g.id ? "chevron.up" : "chevron.down") : "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).padding(.top, 4).accessibilityHidden(true)
        }
        .padding(.vertical, 13).contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityLabel((warn ? "Needs a look. " : "") + g.name + ". " + store.toYou(GroupState.line(g, things)))
    }
}

/// What a group says about itself, worked out from what's in it now.
@MainActor
enum GroupState {
    /// Something is late, or nobody has what it waits on.
    static func needsLook(_ g: ProjectGroup, _ things: [String: GroupThing], now: Date = Date()) -> Bool {
        let today = Calendar.current.startOfDay(for: now)
        return g.refs.compactMap { things[$0] }.contains { t in
            if case .ticket = t { return false }
            if let d = t.due, d < today { return true }
            if case .action(let r) = t, g.waits.contains(t.ref) { return MeetingStore.isNobodys(r.item) }
            return false
        }
    }
    /// Jonas's words, or a plain count when there are none.
    static func line(_ g: ProjectGroup, _ things: [String: GroupThing]) -> String {
        if !g.line.isEmpty { return g.line }
        let n = g.refs.filter { r in things[r].map { $0.kind != .decision } ?? false }.count
        return n == 1 ? "1 thing open" : "\(n) things open"
    }
}

/// What a group waits on, what comes after, what could stop it, and the rest a tap away.
struct GroupBody: View {
    let group: ProjectGroup
    let project: String
    let wide: Bool
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @StateObject private var runner = StepRunner()
    @State private var step: WorkStep?
    @State private var said: ProjectStatus.Item?
    @State private var more: String?
    @State private var renaming = false
    @State private var name = ""

    private func pick(_ refs: [String], _ all: [String: GroupThing]) -> [GroupThing] { refs.compactMap { all[$0] } }

    var body: some View {
        if let page = store.project(named: project) {
            let all = store.groupThings(page)
            let waits = pick(group.waits, all), then = pick(group.then, all), others = pick(group.others, all)
            let risks = others.filter { $0.kind == .risk }, tickets = pick(group.refs, all).filter { if case .ticket = $0 { return true } else { return false } }
            let decided = pick(group.refs, all).filter { $0.kind == .decision }
            let rest = others.filter { t in if case .ticket = t { return false } else { return t.kind != .risk && t.kind != .decision } }
            VStack(alignment: .leading, spacing: wide ? 12 : 18) {
                if wide, !then.isEmpty, !waits.isEmpty {
                    HStack(alignment: .top, spacing: 26) {
                        list("WAITS ON", waits).frame(maxWidth: .infinity, alignment: .topLeading)
                        list("THEN", then).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    if !waits.isEmpty { list("WAITS ON", waits) }
                    if !then.isEmpty { list("THEN", then) }
                }
                if let r = risks.first {
                    Button { open(r, page) } label: {
                        (Text("Could stop it: ").font(Theme.Pic.text).foregroundColor(Theme.warning) + Text(store.named(r.title)).font(Theme.Pic.plain).foregroundColor(Theme.ink))
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                WrapRow(gap: 6, between: 0) {
                    if let m = heard(all) { WordButton("What was said \u{203A}") { push(.meeting(m)) } }
                    if !rest.isEmpty { toggle("Also open, \(rest.count)", "rest") }
                    if risks.count > 1 { toggle("Risks, \(risks.count)", "risks") }
                    if !tickets.isEmpty { toggle("Tickets, \(tickets.count)", "tickets") }
                    if !decided.isEmpty { toggle("Decided, \(decided.count)", "decided") }
                    WordButton("Rename", quiet: true) { name = group.name; renaming = true }
                }
                switch more {
                case "rest": list("ALSO OPEN", rest)
                case "risks": list("RISKS", risks)
                case "tickets": list("TICKETS", tickets)
                case "decided": list("DECIDED", decided)
                default: EmptyView()
                }
            }
            .detail(item: $said) { HeardContextSheet(item: $0, project: project).environmentObject(store) }
            .detail(item: $step) { StepSheet(stepID: $0.id, project: project, push: push, runner: runner).environmentObject(store) }
            .onChange(of: step?.id) { _, now in if now == nil { runner.close() } }
            .alert("Rename this group", isPresented: $renaming) {
                TextField("Name", text: $name)
                Button("Rename") { store.renameGroup(group.id, name, on: project) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func toggle(_ t: String, _ k: String) -> some View {
        WordButton(more == k ? "Hide" : t) { withAnimation(.easeOut(duration: 0.2)) { more = more == k ? nil : k } }.accessibilityHint(more == k ? "" : "Shows them here")
    }

    /// The newest meeting anything in it was said in.
    private func heard(_ all: [String: GroupThing]) -> UUID? {
        pick(group.refs, all).compactMap { t -> (UUID, Date)? in
            switch t {
            case .item(let i, _): return i.sources.filter { store.meeting($0.meetingID) != nil }.max { $0.date < $1.date }.map { ($0.meetingID, $0.date) }
            case .action(let r): return (r.meeting.id, r.meeting.startedAt)
            default: return nil
            }
        }.max { $0.1 < $1.1 }?.0
    }

    private func open(_ t: GroupThing, _ page: ProjectStatus) {
        switch t {
        case .item(let i, _):
            let w = store.work(for: page.name)
            if i.kind == .milestone, let s = w.step(WorkStep.ref(i.id)) { runner.open(s, of: w.whole); step = s } else { said = i }
        case .action(let r): push(.sheet(r.id))
        case .gap: push(.questions)
        case .ticket(let j): push(.jiraItem(j.key))
        }
    }

    private func list(_ head: String, _ things: [GroupThing]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PicLabel(head).padding(.bottom, 2)
            ForEach(things) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func row(_ t: GroupThing) -> some View {
        if let page = store.project(named: project) {
            let late = t.due.map { $0 < Calendar.current.startOfDay(for: Date()) } ?? false
            Button { open(t, page) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(t.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if !under(t).isEmpty { Text(store.named(under(t))).font(Theme.Pic.sub).foregroundStyle(late ? Theme.warning : Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Opens it")
            .contextMenu {
                if let groups = store.projectMap(project)?.groups.filter({ $0.id != group.id }) {
                    Section("Move to another group") { ForEach(groups) { g in Button(g.name) { store.moveToGroup(t.ref, g.id, on: project) } } }
                }
            }
        }
    }

    /// Who has it, when, and its ticket.
    private func under(_ t: GroupThing) -> String {
        func day(_ d: Date?) -> String { d.map { FrontLines.due($0, now: Date()) } ?? "No date" }
        switch t {
        case .item(let i, let d):
            let who = i.holder.map { store.isMe($0) ? "You have it" : TeamName.owner($0) }
            if i.kind == .milestone { return [who, Tell.lower(day(d)), i.isFirm ? nil : "not confirmed", (i.jiraKey ?? "").isEmpty ? nil : i.jiraKey].compactMap { $0 }.joined(separator: ", ") }
            return i.kind == .decision ? i.updatedAt.formatted(.dateTime.month(.wide).day()) : who ?? "Nobody has it"
        case .action(let r): return (r.item.mine == true ? "You" : MeetingStore.isNobodys(r.item) ? "Nobody has it" : TeamName.owner(r.item.owner ?? "")) + ", " + Tell.lower(day(r.input.due))
        case .gap: return "Not known yet"
        case .ticket(let j): return "\(j.key). \(j.status)"
        }
    }
}

/// One group as a page, on iPhone, or where a link leads.
struct ProjectGroupPage: View {
    let project: String
    let id: UUID
    let wide: Bool
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let page = store.project(named: project), let g = store.projectMap(project)?.groups.first(where: { $0.id == id }) {
                    Text(page.name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    BigTitle(g.name, wide: wide)
                    Text(store.named(GroupState.line(g, store.groupThings(page)))).font(Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    GroupBody(group: g, project: project, wide: wide, push: push).padding(.top, 6)
                    WordButton("All of \(page.name) \u{203A}") { push(.project(page.name)) }
                } else {
                    Text("This group isn\u{2019}t there any more.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary)
                    WordButton("Open \(project) \u{203A}") { push(.project(project)) }
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle(project)
    }
}
