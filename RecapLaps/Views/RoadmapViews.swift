import SwiftUI

// A project page you can act on (0.26, approved 2026-12-26): what needs you first, a roadmap whose milestones can be changed, and how it got here.

private func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

/// A question for a new date.
struct DateAsk: Identifiable {
    var id: UUID
    var title: String
    var date: Date
    /// It came from a place on the roadmap, so it's a guess.
    var guessed = false
}

/// Picks a milestone's date.
struct MilestoneDateSheet: View {
    let ask: DateAsk
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle(ask.title, ask.guessed ? "A guess from where you dropped it. Pick the right day." : nil)
                    DatePicker("Date", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().tint(Theme.accentText)
                    Button("Save \(short(date))") { store.setMilestoneDate(ask.id, date, in: project); dismiss() }.buttonStyle(PrimaryButtonStyle())
                    Button("No date yet") { store.setMilestoneDate(ask.id, nil, in: project); dismiss() }.buttonStyle(SecondaryButtonStyle())
                }
                .padding(20).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #endif
        .onAppear { date = ask.date }
    }
}

/// Dates for every milestone that has none, saved together.
struct SetDatesSheet: View {
    let items: [ProjectStatus.Item]
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [UUID: Date] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle("Set dates", "Leave out any you don't know yet.")
                    ForEach(items) { i in
                        DeskCard {
                            Text(ProjectLine.title(i.text)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            if let d = picked[i.id] {
                                HStack {
                                    DatePicker("Date", selection: Binding(get: { d }, set: { picked[i.id] = $0 }), displayedComponents: .date).labelsHidden().tint(Theme.accentText)
                                    Spacer()
                                    Button("Clear") { picked[i.id] = nil }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                                }
                            } else {
                                FlowButtons {
                                    Button("Pick a date") { picked[i.id] = Date().addingTimeInterval(7 * 86_400) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Pick a date for \(ProjectLine.title(i.text))")
                                    Button("It's done") { store.finishMilestone(i.id, true, in: project) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("\(ProjectLine.title(i.text)) is done")
                                }
                            }
                        }
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        UndoCenter.shared.together(picked.count == 1 ? "Set a date" : "Set \(picked.count) dates") { for i in items { if let d = picked[i.id] { store.setMilestoneDate(i.id, d, in: project) } } }
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }
}

struct AddMilestoneSheet: View {
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var hasDate = false
    @State private var date = Date().addingTimeInterval(7 * 86_400)
    @State private var owner = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle("Add a milestone", project)
                    DeskCard {
                        TextField("What will be finished", text: $text, axis: .vertical).font(Theme.body).foregroundStyle(Theme.ink).textFieldStyle(.plain).frame(minHeight: 44)
                        Divider().overlay(Theme.hairline)
                        Toggle("It has a date", isOn: $hasDate).font(Theme.callout).tint(Theme.switchOn).frame(minHeight: 44)
                        if hasDate { DatePicker("Date", selection: $date, displayedComponents: .date).font(Theme.callout).tint(Theme.accentText) }
                        Divider().overlay(Theme.hairline)
                        OwnerRow(owner: owner.isEmpty ? nil : owner) { owner = $0 ?? "" }
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { store.addMilestone(text, date: hasDate ? date : nil, owner: owner.isEmpty ? nil : owner, in: project); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}

/// "Who has it", with everyone the app knows.
struct OwnerRow: View {
    let owner: String?
    let pick: (String?) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        HStack {
            Text("Who has it").font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            Menu {
                let me = AppSettings.userName.trimmingCharacters(in: .whitespaces)
                if !me.isEmpty { Button("Me") { pick(me) } }
                ForEach(store.everyone.filter { $0 != me }, id: \.self) { n in Button(n) { pick(n) } }
                if owner != nil { Divider(); Button("Nobody yet") { pick(nil) } }
            } label: {
                HStack(spacing: 4) { Text(owner ?? "Nobody yet").multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("Who has it: \(owner ?? "nobody yet")")
        }
    }
}

/// Everything that can be done to one milestone, at the top of its sheet.
struct MilestoneControls: View {
    let item: ProjectStatus.Item
    let step: WorkStep
    let project: String
    /// Dealt with, in a few words: the next one can come.
    let done: (String) -> Void
    /// Just finished, so the button rests.
    var resting = false
    var reopened: () -> Void = {}
    /// The team, and what it waits on.
    var more: AnyView = AnyView(EmptyView())
    /// What was said, and asking about it.
    var links: AnyView = AnyView(EmptyView())
    @EnvironmentObject private var store: MeetingStore
    @State private var ask: DateAsk?
    @State private var wording = false
    @State private var typed = ""
    @State private var dropping = false

    private func newDate() { ask = DateAsk(id: item.id, title: step.title, date: step.date.map { max($0, Date()) } ?? Date().addingTimeInterval(7 * 86_400)) }

    /// Heard on the wrong project: it goes with its date, who has it and what was said (0.34.1).
    @ViewBuilder private var projectRow: some View {
        let here = store.project(named: project)
        let others = store.products.filter { $0.id != here?.id }.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        if !others.isEmpty {
            HStack {
                Text("Project").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer(minLength: 12)
                Menu {
                    if !store.knowHow.areas.isEmpty { Section("A whole team") { ForEach(store.knowHow.areas.filter { MeetingLibrary.key($0.name) != MeetingLibrary.key(project) }) { a in Button(a.name) { store.moveRisks([item.id], from: project, to: a.name); done("Moved to \(a.name)") } } } }
                    Section("Move it to") { ForEach(others, id: \.self) { n in Button(n) { store.moveRisks([item.id], from: project, to: n); done("Moved to \(n)") } } }
                } label: {
                    HStack(spacing: 4) { Text(here?.name ?? project).multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                }
                .accessibilityLabel("Project: \(here?.name ?? project). Move it to another")
            }
            Divider().overlay(Theme.hairline)
        }
    }

    var body: some View {
        Group {
            if resting {
                Label("Done", systemImage: "checkmark.circle.fill").font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(minHeight: 52)
            } else if item.closed {
                Button("Not done yet") { store.finishMilestone(item.id, false, in: project); reopened() }.buttonStyle(SecondaryButtonStyle())
            } else {
                HStack(spacing: 10) {
                    Button { store.finishMilestone(item.id, true, in: project); TubeDrums.play(.done); done(StepRun.done) } label: { Label("Mark it done", systemImage: "checkmark") }.buttonStyle(PrimaryButtonStyle())
                    Button("New date", action: newDate).buttonStyle(SmallButtonStyle(primary: false)).fixedSize()
                }
            }
            DeskCard {
                HStack {
                    Text("Date").font(Theme.callout).foregroundStyle(Theme.ink)
                    Spacer(minLength: 12)
                    Button(action: newDate) {
                        HStack(spacing: 4) { Text(step.date.map { short($0) + (step.state == .late ? ", late" : "") } ?? "Set a date"); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Date: \(step.date.map(short) ?? "none"). Change it")
                }
                Divider().overlay(Theme.hairline)
                OwnerRow(owner: item.roamOwner ?? step.who) { store.setMilestoneOwner(item.id, $0, in: project) }
                Divider().overlay(Theme.hairline)
                projectRow
                more
            }
            DeskCard {
                FlowButtons {
                    Button("Change the words") { typed = item.text; wording = true }.buttonStyle(SmallButtonStyle(primary: false))
                    links
                }
            }
            if !item.closed, !resting {
                Button("Take it off the plan") { dropping = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .sheet(item: $ask) { MilestoneDateSheet(ask: $0, project: project).environmentObject(store).sheetStyle() }
        .alert("Change the words", isPresented: $wording) {
            TextField("Milestone", text: $typed)
            Button("Save") { store.editLine(item.id, text: typed, in: project) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Take it off the plan?", isPresented: $dropping, titleVisibility: .visible) {
            Button("Take it off") { store.dropMilestone(item.id, in: project); done("Taken off the plan") }
        } message: { Text("Jonas won't bring it back after a meeting. You can undo it.") }
    }
}

// MARK: What needs you

struct NeedsYouCard: View {
    let page: ProjectStatus
    let work: ProductWork
    let needs: ProjectNeeds
    let loose: [RankedActions.Row]
    let wide: Bool
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("notBackOnTrack") private var settled = ""
    @State private var ask: DateAsk?
    @State private var dating = false

    static func count(_ n: ProjectNeeds, _ loose: [RankedActions.Row]) -> Int { n.late.count + (n.undated.isEmpty ? 0 : 1) + min(loose.count, 2) }

    /// Actions nobody has.
    @MainActor static func loose(_ rows: [RankedActions.Row]) -> [RankedActions.Row] {
        rows.filter { r in r.item.mine != true && ["", "unknown", "none", "team"].contains((r.item.owner ?? "").trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    var body: some View {
        let n = Self.count(needs, loose)
        VStack(alignment: .leading, spacing: 14) {
            if let b = needs.backOnTrack, settled != b.id.uuidString {
                DeskCard(title: "BACK ON TRACK?") {
                    Text("\(ProjectLine.title(b.text)) is done, and nothing else is late.").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    FlowButtons {
                        Button("On track") { store.setStatus(.onTrack, reason: "", in: page.name) }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("Still \(page.level.words.lowercased())") { settled = b.id.uuidString }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            if n > 0 {
                DeskCard(title: "NEEDS YOU · \(n)") {
                    ForEach(needs.late.prefix(3)) { r in
                        late(r)
                        rule(after: r.id == needs.late.prefix(3).last?.id && needs.undated.isEmpty && loose.isEmpty)
                    }
                    if needs.late.count > 3 { Text("\(needs.late.count - 3) more late, on the \(wide ? "roadmap" : "list").").font(Theme.caption).foregroundStyle(Theme.warning) }
                    if !needs.undated.isEmpty {
                        Text(needs.undated.count == 1 ? "1 milestone has no date" : "\(needs.undated.count) milestones have no date").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(needs.undated.prefix(3).map { ProjectLine.title($0.text) }.joined(separator: "; ") + (needs.undated.count > 3 ? "; and \(needs.undated.count - 3) more" : ""))
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        Button("Set dates") { dating = true }.buttonStyle(SmallButtonStyle(primary: false))
                        rule(after: loose.isEmpty)
                    }
                    ForEach(loose.prefix(2)) { r in nobody(r) }
                    if loose.count > 2 { Text("\(loose.count - 2) more actions nobody has, below.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                }
            }
        }
        .sheet(item: $ask) { MilestoneDateSheet(ask: $0, project: page.name).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $dating) { SetDatesSheet(items: needs.undated, project: page.name).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private func rule(after last: Bool) -> some View { if !last { Divider().overlay(Theme.hairline) } }

    @ViewBuilder private func late(_ r: MilestoneOrder.Row) -> some View {
        let t = ProjectLine.title(r.item.text)
        VStack(alignment: .leading, spacing: 6) {
            Label("Was due \(r.due.map(short) ?? "")", systemImage: "exclamationmark.triangle.fill").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.warning)
            Text(t).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                Button("It's done") { store.finishMilestone(r.item.id, true, in: page.name); TubeDrums.play(.done) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityLabel("\(t) is done")
                Button("New date") { ask = DateAsk(id: r.item.id, title: t, date: Date().addingTimeInterval(7 * 86_400)) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("New date for \(t)")
                Button("Not needed") { store.dropMilestone(r.item.id, in: page.name) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("\(t) isn't needed")
            }
        }
    }

    @ViewBuilder private func nobody(_ r: RankedActions.Row) -> some View {
        let who = store.knowHow.area(for: r.item.text, tagged: r.item.area).flatMap { store.knowHow.whoToAsk($0, projects: [page.name]).first }
        VStack(alignment: .leading, spacing: 6) {
            Text("Nobody has \u{201C}\(r.item.text)\u{201D}").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if let who { Text(who.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            FlowButtons {
                if let who { Button("Give it to \(MeetingBrief.first(who.name))") { give(r, who.name) }.buttonStyle(SmallButtonStyle(primary: false)) }
                Menu {
                    Button("Me") { give(r, nil) }
                    ForEach(store.everyone, id: \.self) { n in Button(n) { give(r, n) } }
                } label: {
                    Text(who == nil ? "Give it to someone" : "Someone else").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                }
            }
        }
    }

    private func give(_ r: RankedActions.Row, _ name: String?) {
        store.updateAction(meetingID: r.meeting.id, actionID: r.item.id, label: "\(name ?? "You") \(name == nil ? "have" : "has") it") { a in
            a.owner = name ?? "you"
            a.mine = name == nil
        }
    }
}

// MARK: Milestones as a list

struct MilestonesCard: View {
    let project: String
    let work: ProductWork
    let open: (WorkStep) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var all = false

    var body: some View {
        let steps = work.steps.sorted(by: ProductWork.inOrder)
        let shown = all ? steps : Array(steps.prefix(8))
        DeskCard(title: "MILESTONES · \(steps.filter { $0.state != .done }.count)", trailing: AnyView(
            Button { adding = true } label: { Label("Add", systemImage: "plus").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain).accessibilityLabel("Add a milestone"))) {
            if steps.isEmpty { Text("None yet. Meetings add them, or you can.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(shown) { s in row(s) }
            NavigationLink { PlanBackPage(project: project).roomForBar() } label: { Text("Plan backwards from a date").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                .buttonStyle(.plain).accessibilityHint("Works out start and end dates")
            if steps.count > 8 {
                Button(all ? "Show fewer" : "Show all \(steps.count)") { withAnimation { all.toggle() } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $adding) { AddMilestoneSheet(project: project).environmentObject(store).sheetStyle() }
    }

    private func row(_ s: WorkStep) -> some View {
        let done = s.state == .done
        let when = done ? "Done" + (s.date.map { ", \(short($0))" } ?? "") : s.date.map { (s.state == .late ? "Was due " : "") + short($0) } ?? "No date"
        return HStack(spacing: 4) {
            if let id = s.itemID {
                Button { store.finishMilestone(id, !done, in: project); if !done { TubeDrums.play(.done) } } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(Theme.iconLarge).foregroundStyle(done ? Theme.inkSecondary : s.state == .late ? Theme.warning : Theme.accentText)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(done ? "\(s.title), done. Mark it not done" : "Mark \(s.title) done")
            } else {
                Image(systemName: "list.bullet.indent").foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).accessibilityHidden(true)
            }
            Button { open(s) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(Theme.callout.weight(.semibold)).strikethrough(done).foregroundStyle(done ? Theme.inkSecondary : Theme.ink)
                        Text([when, s.who.map { "\(MeetingBrief.first($0)) has it" }, s.itemID == nil ? "from Jira" : nil].compactMap { $0 }.joined(separator: ". ")).font(Theme.caption)
                            .foregroundStyle(s.state == .late ? Theme.warning : Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Opens it to change")
        }
    }
}

// MARK: The roadmap (iPad and Mac)

/// The tracks, with undated milestones in a row of their own, so they don't look planned for after today.
struct RoadmapCard: View {
    let work: ProductWork
    let project: String
    let openStep: (WorkStep) -> Void
    let openArea: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var ask: DateAsk?

    /// Undated ones nothing is tied to leave the tracks.
    static func split(_ w: ProductWork) -> (tracks: ProductWork, undated: [WorkStep]) {
        let tied = Set(w.waits.flatMap { [$0.from, $0.to] })
        var out = w
        var loose: [WorkStep] = []
        for i in out.areas.indices {
            loose += out.areas[i].steps.filter { $0.date == nil && $0.state == .ahead && !tied.contains($0.id) }
            out.areas[i].steps.removeAll { $0.date == nil && $0.state == .ahead && !tied.contains($0.id) }
        }
        return (out, loose)
    }

    var body: some View {
        let s = Self.split(work)
        DeskCard(title: "ROADMAP", trailing: AnyView(Text("Tap one to change it. Hold and drag it to move its date.").font(Theme.caption).foregroundStyle(Theme.inkSecondary))) {
            if !s.tracks.steps.isEmpty {
                TracksView(work: s.tracks, openStep: openStep, openArea: openArea) { id, column, layout in
                    guard let step = work.step(id), let item = step.itemID else { return }
                    ask = DateAsk(id: item, title: step.title, date: layout.date(at: column, steps: s.tracks.steps, moving: id), guessed: true)
                }
            }
            if !s.undated.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Text("No date yet").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 172, alignment: .leading).padding(.top, 8)
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(s.undated) { u in undated(u) } } }
                }
            }
            if !s.tracks.steps.isEmpty { TrackKey() }
        }
        .sheet(item: $ask) { MilestoneDateSheet(ask: $0, project: project).environmentObject(store).sheetStyle() }
    }

    private func undated(_ u: WorkStep) -> some View {
        Button { openStep(u) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(u.title).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(u.area ?? "No team yet").font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 6).frame(width: 170, alignment: .leading).frame(minHeight: 54)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.ground))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.inkFaint, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(u.id)
        .accessibilityLabel("\(u.title). No date. \(u.area ?? "No team yet")").accessibilityHint("Opens it to set a date")
    }
}

// MARK: How it got here

/// The days something turned, in order, then now and what's next. One small line while the project is new.
struct TurningPointsCard: View {
    let page: ProjectStatus
    let points: TurningPoints
    let ahead: [ProjectLine.Ahead]
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: Date?
    @State private var said: ProjectStatus.Item?

    var body: some View {
        DeskCard(title: "HOW IT GOT HERE") {
            if !points.isStory {
                Text((points.days.first.map { "Started \(ShelfView.day($0.date) == "Today" ? "today" : short($0.date)). " } ?? "") + "This fills in as dates move, milestones finish and decisions are made.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            } else if typeSize.isAccessibilitySize {
                ForEach(points.days) { d in Text(short(d.date)).sectionLabel(); ForEach(d.events) { event($0) } }
            } else {
                let on = points.days.first { $0.date == picked } ?? points.days.last
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Array(points.days.enumerated()), id: \.element.id) { n, d in slot(d, first: n == 0, on: d.date == on?.date) }
                            fixed("Now", late: false, now: true, last: next.isEmpty).id("now")
                            ForEach(Array(next.enumerated()), id: \.element.id) { n, a in fixed(short(a.date), late: false, now: false, last: n == next.count - 1).accessibilityLabel("Ahead, \(short(a.date)): \(a.text)") }
                        }
                    }
                    .onAppear { proxy.scrollTo("now", anchor: .trailing) }
                }
                if let on { ForEach(on.events.prefix(4)) { event($0) }; if on.events.count > 4 { Text("and \(on.events.count - 4) more that day").font(Theme.caption).foregroundStyle(Theme.inkSecondary) } }
            }
        }
        .detail(item: $said) { HeardContextSheet(item: $0, project: page.name).environmentObject(store) }
    }

    private var next: [ProjectLine.Ahead] { ahead.filter { !$0.late } }

    private func symbol(_ k: TurningPoints.Event.Kind) -> String {
        switch k {
        case .moved: return "arrow.right.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .decided: return "diamond.fill"
        case .status: return "flag.fill"
        case .started: return "circle.fill"
        }
    }

    private func rail(_ left: Bool, _ right: Bool, passed: Bool) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(left ? (passed ? Theme.line : Theme.inkFaint) : Color.clear)
            Rectangle().fill(right ? (passed ? Theme.line : Theme.inkFaint) : Color.clear)
        }
        .frame(height: 2)
    }

    private func slot(_ d: TurningPoints.Day, first: Bool, on: Bool) -> some View {
        Button { picked = d.date } label: {
            VStack(spacing: 6) {
                ZStack {
                    rail(!first, true, passed: true)
                    Image(systemName: symbol(d.events.first?.kind ?? .started)).font(on ? Theme.iconLarge : Theme.icon).foregroundStyle(Theme.line).background(Circle().fill(Theme.surface))
                }
                .frame(height: 28)
                Text(short(d.date)).font(Theme.caption2.weight(on ? .bold : .regular)).foregroundStyle(on ? Theme.ink : Theme.inkSecondary).lineLimit(1)
            }
            .frame(width: 84).frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(short(d.date)): " + d.events.map(\.text).joined(separator: ". "))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func fixed(_ words: String, late: Bool, now: Bool, last: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                rail(true, !last, passed: false)
                if now { Circle().fill(Theme.accent).frame(width: 20, height: 20).overlay(Circle().strokeBorder(Theme.line, lineWidth: 2)) }
                else { Circle().fill(Theme.surface).frame(width: 12, height: 12).overlay(Circle().strokeBorder(Theme.line, lineWidth: 2)) }
            }
            .frame(height: 28)
            Text(words).font(Theme.caption2.weight(now ? .bold : .regular)).foregroundStyle(now ? Theme.ink : Theme.inkSecondary).lineLimit(1)
        }
        .frame(width: 84).frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }

    private func event(_ e: TurningPoints.Event) -> some View {
        Button {
            if let id = e.itemID { said = page.items.first { $0.id == id } } else if let m = e.meetingID { push(.meeting(m)) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol(e.kind)).font(Theme.caption).foregroundStyle(Theme.accentText).accessibilityHidden(true)
                Text(e.text).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if e.itemID != nil || e.meetingID != nil { Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(e.itemID == nil && e.meetingID == nil)
        .accessibilityHint(e.itemID != nil ? "Shows what was said" : e.meetingID != nil ? "Opens the meeting" : "")
    }
}
