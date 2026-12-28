import SwiftUI

/// The top of a project, as the approved picture draws it (0.31): its line, one sentence on what's in the way, what to do about it, and what's next.
struct ProjectHead: View {
    let page: ProjectStatus
    let wide: Bool
    let push: (DeskRoute) -> Void
    let openStep: (WorkStep) -> Void
    let openRisk: (ProjectStatus.Item) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var ask: DateAsk?
    @ObservedObject private var talk = AskAnywhere.shared
    @ObservedObject private var undo = UndoCenter.shared
    @ObservedObject private var panel = BesidePage.shared
    /// Something is open beside the page: only its line and what's next.
    private var beside: Bool { wide && (talk.open || undo.telling != nil || panel.page != nil) }
    /// A date was just moved here: the warning and its buttons step aside, as drawn, and stay away until the page is left or the move is undone,
    /// so nothing jumps when the yellow bar goes.
    @State private var movedEntry: UUID?
    private var moved: Bool { movedEntry.map { id in undo.recent.contains { $0.id == id && $0.tell?.project == page.name } } ?? false }
    private func noteMove() { if let e = undo.showing, e.tell?.project == page.name, e.label.hasPrefix("Moved to ") { movedEntry = e.id } }

    private var bad: Bool { page.level == .atRisk || page.level == .offTrack }

    var body: some View {
        let work = store.work(for: page.name)
        let next = Self.next(work.steps)
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            VStack(alignment: .leading, spacing: 10) {
                PicLineView(line: PicLine.build(store.line(for: page.name), page: page)) { p in
                    if let id = p.meetingID { push(.meeting(id)) }
                    else if let id = p.itemID, let s = work.step(WorkStep.ref(id)) { openStep(s) }
                    else if let k = p.key { push(.jiraItem(k)) }
                }
                if !moved, undo.telling == nil || !wide { sentence }
                if !beside, !moved { buttons(work) }
            }
            .glassCard()
            if wide, !beside {
                HStack(alignment: .top, spacing: 16) {
                    nextCard(Array(next.prefix(2)))
                    way.frame(maxWidth: .infinity, alignment: .top)
                    who.frame(maxWidth: .infinity, alignment: .top)
                }
            } else { nextCard(Array(next.prefix(3))) }
        }
        .onAppear(perform: noteMove)
        .onChange(of: undo.showing?.tell) { noteMove() }
        .sheet(item: $ask) { MilestoneDateSheet(ask: $0, project: page.name).environmentObject(store).sheetStyle() }
    }

    /// Late first, then one with no date, then by date.
    static func next(_ steps: [WorkStep]) -> [WorkStep] {
        let open: [WorkStep] = steps.filter { $0.state != .done && $0.itemID != nil }
        let ahead: [WorkStep] = open.filter { $0.state != .late }
        let late: [WorkStep] = open.filter { $0.state == .late }.sorted { a, b in (a.date ?? .distantPast) > (b.date ?? .distantPast) }
        let none: [WorkStep] = ahead.filter { $0.date == nil }
        let dated: [WorkStep] = ahead.filter { $0.date != nil }.sorted { a, b in (a.date ?? .distantFuture) < (b.date ?? .distantFuture) }
        var out: [WorkStep] = Array(late.prefix(1))
        out.append(contentsOf: none.prefix(1))
        out.append(contentsOf: dated)
        out.append(contentsOf: late.dropFirst())
        out.append(contentsOf: none.dropFirst())
        return out
    }

    private var sentence: some View {
        let why = StatusReport.say(page, signals: store.statusSignals(page))
        return HStack(alignment: .top, spacing: 10) {
            Pic(bad ? .warn : .check, 22, color: bad ? Theme.warning : Theme.live).padding(.top, 1)
            Text(why.isEmpty ? "\(page.level.words)." : MeetingBrief.ended(why)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(page.level.words). \(why)")
    }

    private func buttons(_ work: ProductWork) -> some View {
        let step = Self.next(work.steps).first { $0.date != nil } ?? Self.next(work.steps).first
        let owner = Self.next(work.steps).compactMap(\.who).first { !store.isMe($0) }
        return FlowButtons {
            if let step, let id = step.itemID {
                Button("New date") { ask = DateAsk(id: id, title: step.title, date: step.date.map { max($0, Date()) } ?? Date().addingTimeInterval(7 * 86_400)) }.buttonStyle(SmallButtonStyle(primary: true))
            }
            Button("Why?") {
                AskAnywhere.shared.start(store, about: AskAbout(scope: .project(page.name), title: page.name), asking: bad ? "Why is it \(page.level.words.lowercased())?" : "Why is it where it is?")
            }
            .buttonStyle(SmallButtonStyle(primary: step == nil))
            if let owner {
                Button("Tell \(Tell.first(owner))") {
                    let words = StatusReport.say(page, signals: store.statusSignals(page))
                    UndoCenter.shared.telling = Tell(who: owner, project: page.name, words: "\(Tell.first(owner)), \(page.name) is \(page.level.words.lowercased()). \(words.isEmpty ? "" : MeetingBrief.ended(words) + " ")How is your part going?", subject: page.name)
                }
                .buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .padding(.top, 4)
    }

    private func nextCard(_ steps: [WorkStep]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("NEXT")
            if steps.isEmpty { Text("Nothing planned yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(minHeight: 46) }
            ForEach(Array(steps.enumerated()), id: \.element.id) { n, s in
                if moved, wide, s.date == nil, let id = s.itemID {
                    PicRow(title: s.title, detail: "No date", warn: true, first: n == 0) { EmptyView() } end: {
                        Button("Set a date") { ask = DateAsk(id: id, title: s.title, date: Date().addingTimeInterval(7 * 86_400)) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                } else { nextRow(s, n) }
            }
        }
        .glassCard()
    }

    private func nextRow(_ s: WorkStep, _ n: Int) -> some View {
        let when = s.date.map { (s.state == .late ? "Was due " : "") + ShelfView.day($0) } ?? "No date"
        return PicRow(title: s.title, detail: when, warn: s.date == nil || s.state == .late, first: n == 0) { EmptyView() } end: {
            PersonFace(name: s.who.map { store.isMe($0) ? "Me" : $0 })
        }
        // The row opens the step; the circle opens the person.
        .contentShape(Rectangle())
        .onTapGesture { openStep(s) }
        .accessibilityAction(named: "Open \(s.title)") { openStep(s) }
    }

    private var way: some View {
        let risks = page.open(.risk).filter { $0.outOfPlan != true }.sorted { a, b in
            let x = (a.roamOwner ?? "").isEmpty, y = (b.roamOwner ?? "").isEmpty
            return x != y ? x : (a.likelihood ?? 0) * (a.impact ?? 0) > (b.likelihood ?? 0) * (b.impact ?? 0)
        }
        return VStack(alignment: .leading, spacing: 10) {
            PicLabel("IN THE WAY")
            if let r = risks.first {
                let nobody = (r.roamOwner ?? "").isEmpty
                PicRow(r.text, nobody ? "Nobody has it" : "\(MeetingBrief.first(r.roamOwner ?? "")) has it", warn: nobody)
                Button { openRisk(r) } label: { Text(nobody ? "Give it to someone" : "Open it").frame(maxWidth: .infinity) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            } else { Text("Nothing in the way.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(minHeight: 46) }
        }
        .glassCard()
    }

    private var who: some View {
        let list = store.knowHow.areas.compactMap { a in store.knowHow.whoToAsk(a, projects: [page.name]).first.map { (area: a, name: $0.name) } }.prefix(2)
        return VStack(alignment: .leading, spacing: 10) {
            PicLabel("WHO")
            if list.isEmpty { Text("Add your teams in People.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(minHeight: 46) }
            ForEach(Array(list.enumerated()), id: \.element.area.id) { n, x in
                Button { push(.person(x.name)) } label: {
                    PicRow(title: x.area.name, detail: MeetingBrief.first(x.name), first: n == 0) { EmptyView() } end: { PicFace(name: x.name) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .glassCard()
    }
}
