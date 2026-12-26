import SwiftUI

/// The status label: symbol and words, so colour is never the only signal (0.8). Quiet outline, tinted, then solid as it gets worse;
/// blue and orange, never green and red (0.15).
struct StatusPill: View {
    let level: ProjectStatus.Level
    var body: some View {
        Label(level.words, systemImage: level.symbol)
            .font(Theme.caption.weight(.semibold))
            .foregroundStyle(level == .offTrack ? Theme.ground : color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(level == .offTrack ? color : level == .atRisk ? color.opacity(0.16) : Color.clear))
            .overlay(Capsule().strokeBorder(level == .offTrack ? Color.clear : color.opacity(level == .atRisk ? 0.6 : 0.35), lineWidth: 1))
    }
    private var color: Color {
        switch level {
        case .onTrack: return Theme.live
        case .atRisk, .offTrack: return Theme.warning
        case .unknown: return Theme.inkSecondary
        }
    }
}

/// Bars plus words: how firm a line is (heard once, twice, confirmed).
struct FirmMark: View {
    let item: ProjectStatus.Item
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(i < item.firmness ? Theme.line : Theme.hairline)
                    .frame(width: 4, height: CGFloat(6 + i * 3))
            }
            Text(item.firmWords).font(Theme.caption2).foregroundStyle(Theme.inkSecondary).padding(.leading, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.firmWords)
    }
}

/// On a project shelf: the status at a glance, and how many changes wait for a yes.
struct StatusSummaryCard: View {
    let status: ProjectStatus?
    let name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("STATUS").sectionLabel()
                Spacer()
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if let s = status {
                HStack(spacing: 8) {
                    StatusPill(level: s.level)
                    if !s.proposals.isEmpty {
                        Text(s.proposals.count == 1 ? "1 to confirm" : "\(s.proposals.count) to confirm")
                            .font(Theme.caption).foregroundStyle(Theme.accentText)
                    }
                }
                if !s.note.isEmpty { Text(s.note).font(Theme.subheadline).foregroundStyle(Theme.ink).lineLimit(3) }
            } else {
                Text("Builds after each meeting about \(name). Open to build it from past meetings now.")
                    .font(Theme.subheadline).foregroundStyle(Theme.inkSecondary)
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}

/// A project's status page: status, what changed, milestones, risks, decisions, asks, and gaps to ask about. 0.8.
struct ProjectStatusView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @State private var showConfirm = false
    @State private var showReport = false
    @State private var showSnapshot = false
    @State private var building = false
    @State private var showMerge = false
    @State private var showDelete = false
    @Environment(\.dismiss) private var dismiss
    @State private var showClosed = false

    private var status: ProjectStatus? { store.project(named: name) }
    private var projectMeetings: [Meeting] {
        store.keptMeetings.filter { m in MeetingLibrary.projects(of: m).contains { status?.matches($0) ?? (MeetingLibrary.key($0) == MeetingLibrary.key(name)) } }
    }
    private var unfolded: [Meeting] {
        projectMeetings.filter { $0.summary != nil && !(status?.meetingIDs.contains($0.id) ?? false) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = status {
                    Text("Built from \(s.meetingIDs.count == 1 ? "1 meeting" : "\(s.meetingIDs.count) meetings")"
                         + (s.lastMeetingTitle.map { " · updated after \($0)" } ?? ""))
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if !s.proposals.isEmpty {
                        Button { showConfirm = true } label: {
                            HStack {
                                Image(systemName: "checkmark.circle")
                                Text(s.proposals.count == 1 ? "Confirm 1 change" : "Confirm \(s.proposals.count) changes")
                                    .font(Theme.callout.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 14).frame(minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                            .platinumRail(cornerRadius: Theme.Radius.control)
                        }
                        .buttonStyle(.plain)
                    }
                    statusCard(s)
                    Button { showSnapshot = true } label: {
                        Label("Snapshot: the project on one screen", systemImage: "rectangle.grid.2x2")
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    PositionCard(status: s)
                    if let line = StatusBook.changedLine(s) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("WHAT CHANGED LAST MEETING").sectionLabel()
                            Text(line).font(Theme.subheadline).foregroundStyle(Theme.ink)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                    }
                    ForEach(ProjectStatus.Kind.allCases, id: \.self) { kind in
                        let items = kind == .decision ? s.items.filter { $0.kind == .decision && !ItemHistory.wasReplaced($0, on: s) } : s.open(kind)
                        if !items.isEmpty {
                            switch kind {
                            case .milestone: MilestoneTimeline(items: items, status: s)
                            case .decision: DecisionList(items: items, project: s.name)
                            case .risk: RiskSection(status: s)
                            case .ask: AskList(items: items, status: s)
                            default: itemsCard(kind.heading, items, s)
                            }
                        }
                    }
                    if !s.openGaps.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("TO ASK NEXT TIME").sectionLabel()
                            ForEach(s.openGaps, id: \.self) { g in GapRow(text: g, projects: [s.name]) }
                            Text("These also show in My questions when you record a meeting about \(s.name).")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.warning.opacity(0.12)))
                    }
                    let closed = s.items.filter { $0.closed && $0.kind != .decision }
                    if !closed.isEmpty {
                        DisclosureGroup(isExpanded: $showClosed) {
                            ForEach(closed) { it in
                                Text(it.text).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary).strikethrough()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } label: { Text("DONE OR CLOSED · \(closed.count)").sectionLabel() }
                        .tint(Theme.inkSecondary)
                    }
                } else {
                    Text("No status yet. It builds after each meeting about \(name) ends, from its summary.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                if !unfolded.isEmpty {
                    Button { Task { await build() } } label: {
                        HStack(spacing: 8) {
                            if building { ProgressView().tint(Theme.accentText) }
                            Text(building ? "Reading past meetings…"
                                 : unfolded.count == 1 ? "Add 1 past meeting to the status" : "Add \(unfolded.count) past meetings to the status")
                        }
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(building)
                    Text("Each meeting's record goes to Claude with the status so far, oldest first.")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .screenBackground()
        .navigationTitle(status?.name ?? name)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showReport = true } label: { Label("Status report", systemImage: "doc.text") }
                        .disabled(status == nil)
                    Button { showMerge = true } label: { Label("Merge into another project", systemImage: "arrow.triangle.merge") }
                        .disabled(status == nil || store.projects.count < 2)
                    Button(role: .destructive) { showDelete = true } label: { Label("Delete this page", systemImage: "trash") }
                        .disabled(status == nil)
                } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Theme.accentText) }
                .accessibilityLabel("More: report, merge, delete")
            }
        }
        .sheet(isPresented: $showConfirm) {
            StatusConfirmView(name: name).environmentObject(store).sheetStyle()
        }
        .sheet(isPresented: $showReport) {
            StatusReportView(name: name).environmentObject(store).sheetStyle()
        }
        .sheet(isPresented: $showSnapshot) {
            SnapshotView(name: name).environmentObject(store).sheetStyle()
        }
        .onAppear { if Demo.isOn && Demo.screen == "snapshot" { showSnapshot = true } }
        .onAppear { if Demo.isOn && Demo.openReport { Demo.openReport = false; showReport = true } }
        .confirmationDialog("Delete the \(status?.name ?? name) status page?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Delete page", role: .destructive) { store.deleteProject(name); dismiss() }
        } message: {
            Text("Its meetings stay. Use this for a tool or topic that isn't really a project.")
        }
        .confirmationDialog("Merge \(status?.name ?? name) into…", isPresented: $showMerge, titleVisibility: .visible) {
            ForEach(store.projects.filter { $0.id != status?.id }) { p in
                Button(p.name) { store.mergeProject(name, into: p.name) }
            }
        } message: {
            Text("Its lines join the other page, and its name is kept so later meetings land there too.")
        }
    }

    private func build() async {
        building = true
        if store.project(named: name) == nil { store.addProject(name) }
        for m in unfolded.sorted(by: { $0.startedAt < $1.startedAt }) {
            await StatusUpdater.update(meetingID: m.id, store: store)
        }
        building = false
    }

    private func statusCard(_ s: ProjectStatus) -> some View {
        StatusCard(status: s)
    }

    private func itemsCard(_ title: String, _ items: [ProjectStatus.Item], _ s: ProjectStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).sectionLabel().padding(.bottom, 6)
            ForEach(items) { it in
                let pending = s.proposals.first { $0.itemID == it.id && $0.meetingID == s.lastMeetingID }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let p = pending, p.action == .add || p.action == .update {
                            Text(p.action == .add ? "NEW" : "CHANGED").font(Theme.caption2.weight(.bold))
                                .foregroundStyle(p.action == .add ? Theme.live : Theme.warning)
                        }
                        Text(it.text).font(Theme.subheadline).foregroundStyle(Theme.ink)
                    }
                    if let was = it.previousText {
                        Text("was: \(was)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    HistoryLink(item: it, project: s.name)
                    HStack(spacing: 6) {
                        FirmMark(item: it)
                        if let src = it.sources.last {
                            Text("· \(src.meetingTitle), \(ShelfView.day(src.date))").font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                .accessibilityElement(children: .combine)
            }
        }
        .glassCard()
    }
}

/// After a meeting: each proposed change with what was heard, and Looks right or Not right. 0.8.
struct StatusConfirmView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    /// The folded changes (0.9.9): opened by the user, and still folded once the ones above them are answered.
    @State private var showSmaller = false
    @State private var keepFolded = false

    private var status: ProjectStatus? { store.project(named: name) }
    private var waiting: ChangeLines { ChangeLines(status?.proposals ?? [], on: status, keepFolded: keepFolded) }

    var body: some View {
        let lines = waiting
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Each one you confirm becomes firm and goes in reports as stated. Not right puts back what was there.")
                        .font(Theme.subheadline).foregroundStyle(Theme.inkSecondary)
                    ForEach(lines.first) { l in row(l) }
                    if !lines.smaller.isEmpty {
                        Button { showSmaller.toggle() } label: {
                            HStack {
                                Text(lines.foldWords).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: showSmaller ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(showSmaller ? "Open" : "Folded")
                        if showSmaller {
                            ForEach(lines.smaller) { l in row(l) }
                            Button(lines.smaller.count == 1 ? "Looks right: this one" : "Looks right: these \(lines.smaller.count)") {
                                confirm(lines.smaller, last: lines.first.isEmpty)
                            }
                            .buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                    if lines.count == 0 {
                        Text("All caught up.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .screenBackground()
            .navigationTitle("Update \(status?.name ?? name)")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Not the AI's status when the user set their own: that one waits for its own tap (0.9.8).
                let ids = StatusBook.together(lines.first.map(\.main), on: status)
                let yes = lines.first.filter { ids.contains($0.id) }
                if yes.count > 1 {
                    VStack(spacing: 2) {
                        // Many changes at once (a first meeting): one tap for all (0.8.2).
                        Button {
                            confirm(yes, last: yes.count == lines.count)
                        } label: {
                            Text(lines.smaller.isEmpty ? "Looks right: all \(yes.count)" : "Looks right: these \(yes.count)")
                                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.onAccent)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                                .platinumRail(cornerRadius: Theme.Radius.control)
                        }
                        .buttonStyle(.plain)
                        Button("Keep the rest as heard once") { dismiss() }
                            .font(Theme.subheadline).foregroundStyle(Theme.accentText)
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 4)
                    .background(Theme.ground)
                }
            }
        }
    }

    /// Several lines at once: only ones in sight.
    private func confirm(_ yes: [ChangeLines.Line], last: Bool) {
        guard let s = status else { return }
        if !waiting.smaller.isEmpty { keepFolded = true }
        store.confirmLines(s, yes)
        Platform.announce("\(yes.count) confirmed")
        if last { dismiss() }
    }

    private func row(_ l: ChangeLines.Line) -> some View {
        let p = l.main
        return VStack(alignment: .leading, spacing: 8) {
            Text(p.label).font(Theme.caption2.weight(.bold))
                .foregroundStyle(p.action == .add ? Theme.live : p.action == .close ? Theme.inkSecondary : Theme.warning)
            Text(p.text).font(Theme.callout).foregroundStyle(Theme.ink)
            if let h = p.heard {
                Text(p.action == .status ? "Why: \(h)" : "Heard: \"\(h)\"").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            Text("\(p.meetingTitle), \(ShelfView.day(p.date))").font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
            ForEach(l.also) { o in
                Text("Also \(o.meetingTitle), \(ShelfView.day(o.date)): \(o.text)").font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
            }
            HStack(spacing: 8) {
                Button { act(l, confirm: true) } label: {
                    Text("Looks right").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.control)
                }
                .buttonStyle(.plain)
                Button { act(l, confirm: false) } label: {
                    Text("Not right").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                }
                .buttonStyle(.plain)
            }
            if l.isOpenRisk {
                MoveRiskMenu(ids: l.all.compactMap(\.itemID), project: name)
                    .font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
        }
        .glassCard()
    }

    private func act(_ l: ChangeLines.Line, confirm: Bool) {
        guard let s = status else { return }
        if !waiting.smaller.isEmpty { keepFolded = true }
        store.changeProject(confirm ? "Confirmed: \(l.main.text)" : "Put back: \(l.main.text)", from: s,
                            to: confirm ? StatusBook.confirm(l, in: s) : StatusBook.reject(l, in: s))
        store.judged(kept: confirm ? 1 : 0, not: confirm ? 0 : 1)
        Platform.announce(confirm ? "Confirmed" : "Put back")
    }
}

/// A status report written from the page, in three formats, with the gaps it still has. 0.8.
struct StatusReportView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var format: StatusReport.Format = .weekly
    @State private var copied = false

    private var status: ProjectStatus? { store.project(named: name) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let s = status {
                        let n = StatusBook.confirmedCount(s)
                        Text("Week of \(Date().formatted(.dateTime.month(.abbreviated).day())) · \(n.confirmed) of \(n.total) lines confirmed")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        Picker("Format", selection: $format) {
                            ForEach(StatusReport.Format.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(StatusReport.sections(s, format: format, signals: store.statusSignals(s)), id: \.title) { sec in
                                VStack(alignment: .leading, spacing: 3) {
                                    if !sec.title.isEmpty { Text(sec.title).sectionLabel() }
                                    ForEach(sec.lines, id: \.self) { Text($0).font(Theme.subheadline).foregroundStyle(Theme.ink) }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .glassCard()
                        .textSelection(.enabled)
                        if !s.openGaps.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("REPORT GAPS · \(s.openGaps.count)").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.warning)
                                ForEach(s.openGaps, id: \.self) { Text($0).font(Theme.subheadline).foregroundStyle(Theme.ink) }
                                Text("In My questions for the next \(s.name) meeting.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.warning.opacity(0.12)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .screenBackground()
            .navigationTitle("Status report")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if let s = status {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: StatusReport.text(s, format: format, signals: store.statusSignals(s))) { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel("Share report")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let s = status {
                    Button {
                        Platform.pasteboardString = StatusReport.text(s, format: format, signals: store.statusSignals(s))
                        copied = true
                        Platform.announce("Report copied")
                    } label: {
                        Text(copied ? "Copied" : "Copy report")
                            .font(Theme.heading()).foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                            .platinumRail(cornerRadius: Theme.Radius.card)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            .onChange(of: format) { _, _ in copied = false }
        }
    }
}

/// Milestones as a timeline: dated ones first, soonest first, each with its date; then the ones
/// with no date yet, in the order they were first heard. Worked out on the device from the milestone's own words.
struct MilestoneTimeline: View {
    let items: [ProjectStatus.Item]
    let status: ProjectStatus
    @EnvironmentObject private var store: MeetingStore

    /// Jira items this page's milestones can link to (0.9.3): its Jira project's, else every dated one.
    private var candidates: [JiraItem] {
        let mine = JiraMilestones.dated(store.jiraItems(forPage: status.name))
        return mine.isEmpty ? JiraMilestones.dated(store.jira.items) : mine
    }

    var body: some View {
        let rows = MilestoneOrder.rows(items)
        let dated = rows.filter { $0.due != nil }
        let undated = rows.filter { $0.due == nil }
        VStack(alignment: .leading, spacing: 0) {
            let differ = rows.filter { r in differs(r) != nil }.count
            let title: String = "MILESTONES · \(dated.count) DATED, \(undated.count) NOT YET"
            let extra: String = differ > 0 ? " · \(differ) DATES DIFFER" : ""
            Text(title + extra).sectionLabel().padding(.bottom, 8)
            ForEach(Array(dated.enumerated()), id: \.element.id) { i, r in
                step(r, isLast: i == dated.count - 1 && undated.isEmpty, dated: true)
            }
            if !undated.isEmpty {
                Text("NO DATE YET · IN THE ORDER FIRST HEARD").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                    .padding(.top, dated.isEmpty ? 0 : 10).padding(.bottom, 4)
                ForEach(Array(undated.enumerated()), id: \.element.id) { i, r in
                    step(r, isLast: i == undated.count - 1, dated: false)
                }
            }
            jiraOnly(rows)
        }
        .textSelection(.enabled)
        .glassCard()
    }

    /// Jira's date when it disagrees with the meeting's by more than two days, unless the user picked one.
    private func differs(_ r: MilestoneOrder.Row) -> Date? {
        guard r.item.reportUses == nil, let due = r.due, let j = JiraMilestones.link(r.item, among: candidates)?.item,
              let end = j.targetEnd, abs(end.timeIntervalSince(due)) > 2 * 86400 else { return nil }
        return end
    }

    private func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    /// The milestone's Jira item, its status and date problems, with the choices (0.9.3).
    @ViewBuilder private func jiraLine(_ r: MilestoneOrder.Row) -> some View {
        // A key the user chose (a proposed NEW-n too) is found in the whole book (Fable review).
        let explicit = r.item.jiraKey.flatMap { $0.isEmpty ? nil : store.jira.item($0) }
        let link = explicit.map { (item: $0, suggested: false) } ?? JiraMilestones.link(r.item, among: candidates)
        let canPropose = store.jiraProject(forPage: status.name) != nil
        if !candidates.isEmpty || r.item.jiraKey != nil {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let l = link {
                    (l.item.keyText + Text(" · \(l.item.status)\(l.suggested ? " · suggested" : "")"))
                        .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                    if let end = l.item.targetEnd, end < Date(), !l.item.isDone, JiraMilestones.notStarted(l.item) {
                        badge("Late and still not started")
                    }
                    if let end = differs(r) { badge("Dates differ: Jira says \(day(end))") }
                } else if !candidates.isEmpty {
                    badge("Not in Jira")
                }
                Menu {
                    ForEach(candidates.sorted { ($0.targetEnd ?? .distantFuture) < ($1.targetEnd ?? .distantFuture) }.prefix(40)) { j in
                        Button { store.linkMilestone(r.item.id, to: j.key, in: status.name) } label: {
                            Label("\(j.key) · \(j.summary)", systemImage: JiraIcon.symbol(j.type))
                        }
                    }
                    Divider()
                    Button("Not in Jira") { store.linkMilestone(r.item.id, to: "", in: status.name) }
                    if r.item.jiraKey != nil { Button("Match by words again") { store.linkMilestone(r.item.id, to: nil, in: status.name) } }
                } label: {
                    Text(link == nil ? "Link to Jira" : "Change link").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44)
                }
            }
            if let end = differs(r), let due = r.due {
                FlowButtons {
                    Button("Use \(day(due)) in reports") { store.useDate("meeting", for: r.item.id, in: status.name) }
                        .buttonStyle(SmallButtonStyle(primary: false))
                    Button("Use \(day(end))") { useJira(end, r.item) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            if link == nil, canPropose, r.item.jiraKey != "" {
                Button("Propose an epic") { propose(r.item) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        }
    }

    private func badge(_ t: String) -> some View {
        Text(t).font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Theme.riskYellow.opacity(0.3)))
    }

    /// Reports quote Jira's date: the milestone's date words become Jira's, kept as the user's choice. Undoable.
    private func useJira(_ end: Date, _ it: ProjectStatus.Item) {
        // Everything before the last semicolon stays; the date words become Jira's, with the year.
        let head = it.text.range(of: ";", options: .backwards).map { String(it.text[..<$0.lowerBound]) } ?? it.text
        let when = end.formatted(.dateTime.month(.abbreviated).day().year())
        store.editProject(status.name, label: "Reports use Jira's date") { p in
            guard let i = p.items.firstIndex(where: { $0.id == it.id }) else { return }
            p.items[i].previousText = it.text
            p.items[i].text = "\(head); \(when)"
            p.items[i].reportUses = "jira"
        }
    }

    /// A milestone nobody put in Jira becomes a proposed epic for the import file (never Jira itself).
    private func propose(_ it: ProjectStatus.Item) {
        guard let project = store.jiraProject(forPage: status.name) else { return }
        let head = it.text.split(separator: ";").first.map(String.init) ?? it.text
        if let key = try? store.jiraCreate(project: project, type: "Epic", summary: head.trimmingCharacters(in: .whitespaces)) {
            store.linkMilestone(it.id, to: key, in: status.name)
            Platform.announce("Proposed \(key) for the import file")
        }
    }

    /// Dated Jira items on this project that no milestone here talks about, late or due in the next 3 months.
    @ViewBuilder private func jiraOnly(_ rows: [MilestoneOrder.Row]) -> some View {
        let linked = Set(rows.compactMap { JiraMilestones.link($0.item, among: candidates)?.item.key })
        let mine = JiraMilestones.dated(store.jiraItems(forPage: status.name))
        let soon = Date().addingTimeInterval(92 * 86400)
        let only = mine.filter { !linked.contains($0.key) && !$0.isDone && ($0.targetEnd ?? .distantFuture) < soon }
            .sorted { $0.targetEnd! < $1.targetEnd! }
        if !only.isEmpty {
            Text("IN JIRA, NOT HEARD IN MEETINGS · \(only.count)").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                .padding(.top, 10).padding(.bottom, 4)
            ForEach(only.prefix(8)) { j in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(j.summary).font(Theme.subheadline).foregroundStyle(Theme.ink)
                        (j.keyText + Text(" · \(j.status)\(j.assignee.map { " · \($0)" } ?? " · No owner")")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    let late = (j.targetEnd ?? .distantFuture) < Date()
                    Text((late ? "Late · " : "") + day(j.targetEnd!)).font(Theme.caption.weight(.bold))
                        .foregroundStyle(late ? Theme.warning : Theme.inkSecondary)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func step(_ r: MilestoneOrder.Row, isLast: Bool, dated: Bool) -> some View {
        let pending = status.proposals.first { $0.itemID == r.item.id && $0.meetingID == status.lastMeetingID }
        return HStack(alignment: .top, spacing: 12) {
            Circle()
                .strokeBorder(dated ? Theme.accentText : Theme.line, lineWidth: 2)
                .background(Circle().fill(dated ? Theme.accentText.opacity(0.25) : Color.clear))
                .frame(width: 12, height: 12)
                .padding(.top, 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if dated { DueBadge(due: r.due) }
                    if let p = pending, p.action == .add || p.action == .update {
                        Text(p.action == .add ? "NEW" : "CHANGED").font(Theme.caption2.weight(.bold))
                            .foregroundStyle(p.action == .add ? Theme.live : Theme.warning)
                    }
                }
                Text(r.item.text).font(Theme.subheadline).foregroundStyle(Theme.ink)
                if let was = r.item.previousText {
                    Text("was: \(was)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                HistoryLink(item: r.item, project: status.name)
                jiraLine(r)
                HStack(spacing: 6) {
                    FirmMark(item: r.item)
                    if let src = r.item.sources.last {
                        Text("· \(src.meetingTitle), \(ShelfView.day(src.date))").font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                    }
                }
            }
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The line down the left joins the steps, so the order reads at a glance: drawn behind the row, so it runs
        // the row's full height (Fable review).
        .background(alignment: .topLeading) {
            if !isLast {
                Rectangle().fill(Theme.line).frame(width: 2).padding(.top, 17).padding(.leading, 5)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Decisions for focus: grouped by the meeting that made them, newest first; each a bold lead and
/// the rest in a quieter line; the newest three meetings open, the rest a tap away.
struct DecisionList: View {
    let items: [ProjectStatus.Item]
    var project = ""
    @State private var showAll = false

    var body: some View {
        let groups = DecisionFlow.groups(items)
        let shown = showAll ? groups : Array(groups.prefix(3))
        VStack(alignment: .leading, spacing: 10) {
            Text("DECIDED · \(items.count)").sectionLabel()
            ForEach(shown) { g in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(ShelfView.day(g.date)) · \(g.title)")
                        .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.line.opacity(0.14)))
                    ForEach(g.items) { it in
                        let parts = DecisionFlow.split(it.text)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "checkmark.seal.fill").font(Theme.caption).foregroundStyle(Theme.live)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(parts.lead).font(Theme.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                if !parts.rest.isEmpty {
                                    Text(parts.rest).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                HistoryLink(item: it, project: project)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if groups.count > 3 {
                Button(showAll ? "Show fewer" : "Show \(groups.count - 3) earlier meetings") { showAll.toggle() }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .glassCard()
    }
}
