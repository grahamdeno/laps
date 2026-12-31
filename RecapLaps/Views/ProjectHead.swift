import SwiftUI

/// The top of a project, as the approved picture draws it (0.31): its line, one sentence on what's in the way, what to do about it, and what's next.
struct ProjectHead: View {
    let page: ProjectStatus
    let wide: Bool
    let push: (DeskRoute) -> Void
    let openStep: (WorkStep) -> Void
    let openRisk: (ProjectStatus.Item) -> Void
    @ObservedObject var runner: StepRunner
    @EnvironmentObject private var store: MeetingStore
    @State private var ask: DateAsk?
    @State private var all = false
    @State private var status = false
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
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            VStack(alignment: .leading, spacing: 10) {
                PicLineView(line: PicLine.build(store.line(for: page.name), page: page)) { p in
                    if let id = p.meetingID { push(.meeting(id)) }
                    else if let id = p.itemID, let s = work.step(WorkStep.ref(id)) { openStep(s) }
                    else if let k = p.key { push(.jiraItem(k)) }
                }
                if !moved, undo.telling == nil || !wide { sentence(work) }
                if !beside, !moved { buttons(work) }
            }
            .glassCard()
            if wide, !beside {
                HStack(alignment: .top, spacing: 16) {
                    lists(work).frame(maxWidth: .infinity, alignment: .top)
                    // Half the width for the work, so titles keep their room (0.48).
                    VStack(alignment: .leading, spacing: 16) { way; who }.frame(maxWidth: .infinity, alignment: .top)
                }
            } else { lists(work) }
        }
        .onAppear(perform: noteMove)
        .onChange(of: undo.showing?.tell) { noteMove() }
        .sheet(item: $ask) { MilestoneDateSheet(ask: $0, project: page.name).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $status) { SetStatusSheet(status: page).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private func sentence(_ work: ProductWork) -> some View {
        let late = StepRun.order(work.whole).filter { $0.state == .late }
        if page.level == .onTrack, let first = late.first {
            // On track above dates that have passed is a contradiction: say both, and let the user decide.
            HStack(alignment: .center, spacing: 10) {
                Button { openStep(first) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Pic(.warn, 22, color: Theme.warning).padding(.top, 1)
                        Text("Marked on track, but \(late.count == 1 ? "1 date has" : "\(late.count) dates have") passed").font(Theme.Pic.say).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens the first late one")
                Spacer(minLength: 0)
                // On a phone it's with the buttons under it, so the words keep their room.
                if wide { Button("Change status") { status = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize() }
            }
        } else {
            let why = StatusReport.say(page, signals: store.statusSignals(page))
            HStack(alignment: .top, spacing: 10) {
                Pic(bad ? .warn : .check, 22, color: bad ? Theme.warning : Theme.live).padding(.top, 1)
                Text(why.isEmpty ? "\(page.level.words)." : MeetingBrief.ended(why)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(page.level.words). \(why)")
        }
    }

    private func buttons(_ work: ProductWork) -> some View {
        let next = StepRun.order(work.whole), step = next.first
        // Whoever has what's late, or what's next: never someone from further down the list, who has nothing to do with it (0.74).
        let late = next.filter { $0.state == .late }
        let owner = (late.isEmpty ? Array(next.prefix(1)) : late).compactMap(\.who).first { !store.isMe($0) }
        return FlowButtons {
            if !wide, page.level == .onTrack, step?.state == .late { Button("Change status") { status = true }.buttonStyle(SmallButtonStyle(primary: false)) }
            if let step, let id = step.itemID {
                Button("New date") { ask = DateAsk(id: id, title: step.title, date: step.date.map { max($0, Date()) } ?? Date().addingTimeInterval(7 * 86_400)) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityLabel("New date for \(step.title)")
            }
            Button("Why?") {
                AskAnywhere.shared.start(store, about: AskAbout(scope: .project(page.name), title: page.name), asking: bad ? "Why is it \(page.level.words.lowercased())?" : "Why is it where it is?")
            }
            .buttonStyle(SmallButtonStyle(primary: step == nil))
            if let owner {
                Button("Tell \(TeamName.owner(owner))") {
                    let words = StatusReport.say(page, signals: store.statusSignals(page))
                    UndoCenter.shared.telling = Tell(who: owner, project: page.name, words: "\(Tell.first(owner)), \(page.name) is \(page.level.words.lowercased()). \(words.isEmpty ? "" : MeetingBrief.ended(words) + " ")How is your part going?", subject: page.name)
                }
                .buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .padding(.top, 4)
    }

    // MARK: What's late, and what's next

    /// The rows as they were when the first one was opened or ticked, so nothing moves under a finger.
    private struct Shown: Identifiable { var id: String; var itemID: UUID; var title: String; var late: Bool; var step: WorkStep?; var left: String? }

    private func shown(_ work: ProductWork) -> [Shown] {
        if runner.run.isOn {
            return runner.run.list.map { e in Shown(id: e.id, itemID: e.itemID, title: e.title, late: e.late, step: work.step(e.id), left: runner.run.left[e.id]?.words) }
        }
        return StepRun.order(work.whole).compactMap { s in s.itemID.map { Shown(id: s.id, itemID: $0, title: s.title, late: s.state == .late, step: s) } }
    }

    @ViewBuilder private func lists(_ work: ProductWork) -> some View {
        let every = shown(work), late = every.filter(\.late), next = every.filter { !$0.late }
        // The one that's open is always in sight.
        let far = runner.run.at.flatMap { a in (late.firstIndex { $0.id == a } ?? -1) > 2 || (next.firstIndex { $0.id == a } ?? -1) > 2 ? a : nil } != nil
        let whole = all || far, cut = max(0, late.count - 3) + max(0, next.count - 3)
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            if !late.isEmpty { card("LATE, \(late.filter { $0.left == nil }.count)", whole ? late : Array(late.prefix(3)), work) }
            if !next.isEmpty { card("NEXT", whole ? next : Array(next.prefix(3)), work) }
            if every.isEmpty {
                VStack(alignment: .leading, spacing: 10) { PicLabel("NEXT"); Text("Nothing planned yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(minHeight: 46) }.glassCard()
            }
            if cut > 0, !far {
                Button(all ? "Show fewer" : "Show all \(every.count)") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } }
                    .font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private func card(_ head: String, _ rows: [Shown], _ work: ProductWork) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PicLabel(head).padding(.bottom, 4)
            ForEach(Array(rows.enumerated()), id: \.element.id) { n, s in
                if n > 0 { Divider().overlay(Theme.hairline) }
                row(s, work)
            }
        }
        .glassCard()
    }

    private func row(_ s: Shown, _ work: ProductWork) -> some View {
        let on = runner.run.at == s.id, gone = s.left != nil, who = s.step?.who
        let date = s.step?.date.map { (s.late ? "Was due " : "") + ShelfView.day($0) } ?? "No date"
        let has = who.map { store.isMe($0) ? "you have it" : "\(MeetingBrief.first($0)) has it" }
        let holder: String = has ?? "no owner heard yet"
        let detail: String = s.left ?? "\(date), \(holder)"
        let guess = who == nil && !gone ? StepRun.named(in: s.title, people: store.everyone.filter { !store.isMe($0) }) : nil
        return HStack(alignment: .top, spacing: 4) {
            Button { tick(s, work) } label: {
                Image(systemName: gone ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(gone ? Theme.accentText : Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(gone).accessibilityLabel(gone ? "\(s.title). \(s.left ?? "")" : "Mark \(s.title) done")
            VStack(alignment: .leading, spacing: 6) {
                Button { if let x = s.step { openStep(x) } } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(Theme.Pic.text).strikethrough(gone).foregroundStyle(gone ? Theme.inkSecondary : Theme.ink).fixedSize(horizontal: false, vertical: true)
                            // Orange means late, and nothing else.
                            Text(detail).font(Theme.Pic.sub).foregroundStyle(s.late && !gone ? Theme.warning : Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        if who == nil || gone { Image(systemName: "chevron.right").font(Theme.callout).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                // As tall as its words at this width: a button under a two-line title sat on its last line (0.64).
                .fixedSize(horizontal: false, vertical: true)
                .buttonStyle(.plain).disabled(s.step == nil).accessibilityHint("Opens its details").accessibilityAddTraits(on ? .isSelected : [])
                if let guess {
                    Button("Give it to \(MeetingBrief.first(guess))?") { store.setMilestoneOwner(s.itemID, guess, in: page.name) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityLabel("Give \(s.title) to \(guess)")
                }
            }
            if let who, !gone {
                PersonFace(name: store.isMe(who) ? "Me" : who).frame(minHeight: 44)
                Image(systemName: "chevron.right").font(Theme.callout).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(on ? Theme.selected : .clear).padding(.horizontal, -8))
    }

    private func tick(_ s: Shown, _ work: ProductWork) {
        let steps = work.whole
        // The order is taken before it changes.
        store.finishMilestone(s.itemID, true, in: page.name)
        TubeDrums.play(.done)
        withAnimation(.easeOut(duration: 0.2)) { runner.ticked(s.id, of: steps) }
    }

    private var way: some View {
        let risks = page.open(.risk).filter { $0.outOfPlan != true }.sorted { a, b in
            let x = (a.roamOwner ?? "").isEmpty, y = (b.roamOwner ?? "").isEmpty
            return x != y ? x : (a.likelihood ?? 0) * (a.impact ?? 0) > (b.likelihood ?? 0) * (b.impact ?? 0)
        }
        return VStack(alignment: .leading, spacing: 10) {
            PicLabel("IN THE WAY")
            if let r = risks.first {
                let nobody = r.holder == nil
                PicRow(r.text, nobody ? "No owner heard yet" : "\(MeetingBrief.first(r.holder ?? "")) has it", warn: nobody)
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
