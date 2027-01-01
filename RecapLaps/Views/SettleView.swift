import SwiftUI

/// The settling (0.12): the voices of a meeting run together into one line, the project's line, and what changed lands on it. One project
/// at a time, one "That's right". Used when a meeting ends and for whatever waits on Today. Nothing here is decided without a tap, and
/// Later leaves everything where it is.
struct SettleView: View {
    let source: Settle.Source
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var summaries = SummaryState.shared
    @ObservedObject private var starter = Starter.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular && (width == 0 || width >= 700) }
    #else
    private var wide: Bool { width == 0 || width >= 700 }
    #endif
    /// Columns only where they have room: a narrow window on the Mac gets one (0.74).
    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @State private var settled = false
    /// Steps answered or left for later here, so one that comes back with folded changes isn't asked twice.
    @State private var passed: Set<String> = []
    @State private var finished: [String] = []
    @State private var dropped: Set<UUID> = []
    @State private var showSmaller = false
    @State private var showSummary = false
    @State private var closer = false
    @State private var setting: ProjectStatus?
    @State private var editing: Settle.Act?
    @State private var said: Said?
    /// What was settled here that touches someone else, by step, so Undo takes it back out (0.31).
    @State private var touched: [String: [TellAfter.Change]] = [:]
    @State private var opened: Set<String> = []
    private var people: [TellAfter.Person] { TellAfter.people(touched.keys.sorted().flatMap { touched[$0] ?? [] }, isMe: { store.isMe($0) }).filter { !skipped.contains($0.id) } }
    /// The list of who to tell is open, and who was skipped on it (0.36).
    @State private var telling = false
    @State private var skipped: Set<String> = []
    private var untold: [TellAfter.Person] { people.filter { !opened.contains($0.id) } }

    struct Said: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let project: String }

    init(source: Settle.Source, done: @escaping () -> Void) {
        self.source = source
        self.done = done
    }
    init(meetingID: UUID, done: @escaping () -> Void) { self.init(source: .meeting(meetingID), done: done) }

    private var meeting: Meeting? { if case .meeting(let id) = source { return store.meeting(id) } else { return nil } }
    private var steps: [Settle.Step] { store.settleSteps(source).filter { !passed.contains($0.id) } }
    private var updating: Bool { if case .meeting(let id) = source { return summaries.folding.contains(id) } else { return false } }

    var body: some View {
        Group {
            if let m = meeting, let g = m.given {
                // Something given to Jonas (0.52): what he couldn't read first, then what he found beside it.
                if !g.asks.isEmpty { UnsureView(meeting: m, done: done) }
                else if m.summary == nil { writing }
                else if !closer, !updating, steps.compactMap(\.project).count > 1 { together(m) }
                else if wide { HStack(alignment: .top, spacing: 0) { GivenOriginal(meeting: m, marks: marks(m)).frame(maxWidth: 420); ready } }
                else { ready }
            } else if case .meeting = source, meeting?.summary == nil { writing } else { ready }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground()
        // Dark, like the meeting it follows (0.31).
        .environment(\.colorScheme, meeting?.given == nil ? .dark : scheme)
        .sheet(item: $setting) { SetStatusSheet(status: $0).environmentObject(store).sheetStyle() }
        .sheet(item: $editing) { ActionEditSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
        .onDisappear {
            if Demo.isOn { TellLater.shared.clear() }
            // Today is brought up to date from what was just confirmed (0.75).
            if case .meeting(let id) = source, !finished.isEmpty { Task { await DayWorker.shared.wentThrough(id, store) } }
        }
        .sheet(item: $said) { HeardContextSheet(item: $0.item, project: $0.project).environmentObject(store).sheetStyle() }
    }

    /// Given for several projects (0.64, drawing 70): what changes on each, under its name, with one yes.
    private func together(_ m: Meeting) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle(m.title, wide: wide)
                    Text(GivenGroup.line(m)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                EndedChanges(meeting: m, label: "Ready to approve", own: true, headed: true, steps: steps, look: { closer = true }, later: {}, summary: {})
                Button("Not now", action: done).buttonStyle(SecondaryButtonStyle())
            }
            .padding(20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) { InlineUndo() }
    }

    // MARK: Before the words are in

    private var writing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(meeting?.title ?? "").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            if let meeting { VoicesRow(meeting: meeting) }
            if let id = meeting?.id, let why = summaries.failed[id] {
                SummaryFailed(meetingID: id, why: why)
                Spacer()
            } else if Keychain.readAPIKey() == nil {
                Text("Add your AI key in Settings to get a summary. The meeting is saved.").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer()
            } else {
                Spacer()
                PicWave().frame(height: 150)
                Text(meeting?.given?.isWaiting == true ? "Reading it" : "Working out what changed").font(Theme.Pic.big).foregroundStyle(Theme.ink).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                Text("You can leave. It will be waiting on Today.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                Spacer()
            }
            Button("Leave", action: done).buttonStyle(SecondaryButtonStyle())
        }
        .padding(20)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
    }

    // MARK: Where things stand now

    private var ready: some View {
        let left = steps
        let step = left.first
        return ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                if let meeting, let g = meeting.given { GivenHead(meeting: meeting, given: g, wide: wide) }
                if let meeting, meeting.given == nil { WrapCard(meeting: meeting) }
                if let step { page(step) } else { end }
                if let meeting, meeting.given != nil { StillNotAnswered(meeting: meeting) }
                // Who to tell stands alone, as drawn: both were on the step before.
                if step != nil || people.isEmpty {
                    if let meeting { VoicesRow(meeting: meeting) }
                    if meeting?.summary != nil { summary }
                }
            }
            .padding(.horizontal, wide ? 44 : 18).padding(.top, wide ? 32 : 12).padding(.bottom, 14)
            .frame(maxWidth: 1140, alignment: .leading)
            .frame(maxWidth: .infinity)
            .id(step?.id ?? "end")
        }
        // After a meeting there's no bar at the top, so the words must not run under the clock.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.ground) }
        .safeAreaInset(edge: .bottom) { buttons(step, left.count) }
        .task(id: step?.id) {
            guard !settled else { return }
            if still || spoken { settled = true; return }
            try? await Task.sleep(nanoseconds: 350_000_000)
            withAnimation(.easeInOut(duration: 0.8)) { settled = true }
        }
    }

    @ViewBuilder private func page(_ step: Settle.Step) -> some View {
        let page = step.project.flatMap { store.project(named: $0) }
        let lines = ChangeLines(step.others, on: page)
        let n = lines.first.count + lines.smaller.count + step.actions.count
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            Text(step.project ?? "Not about one project").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            BigTitle(n == 0 ? "How is \(step.project ?? "it") doing?" : n == 1 ? "1 thing changed" : "\(n) things changed", wide: wide)
        }
        if let name = step.project { SettledLine(line: PicLine.build(store.line(for: name), page: page, afterMove: 1), landed: settled) }
        let shown = lines.first + (showSmaller ? lines.smaller : [])
        if wide {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: meeting?.given == nil ? 3 : 1), alignment: .leading, spacing: 16) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in changeCard(l, page, step.project ?? "").modifier(Landing(index: i, landed: settled)) }
                ForEach(Array(step.actions.enumerated()), id: \.element.id) { i, a in actionCard(a).modifier(Landing(index: shown.count + i, landed: settled)) }
            }
            fold(lines)
        } else {
            if !shown.isEmpty || !step.actions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                        PicRow(title: title(l, page), detail: about(l, page), first: i == 0) { EmptyView() } end: { Menu { changeMenu(l, page, step.project ?? "") } label: { mark(true) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Change: \(l.main.text)") }
                            .modifier(Landing(index: i, landed: settled))
                    }
                    ForEach(Array(step.actions.enumerated()), id: \.element.id) { i, a in
                        PicRow(title: said(a), detail: when(a), warn: nobody(a), first: i == 0 && shown.isEmpty) { EmptyView() } end: { Menu { actionMenu(a) } label: { mark(!dropped.contains(a.id)) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Change: \(a.item.text)") }
                            .opacity(dropped.contains(a.id) ? 0.5 : 1)
                            .modifier(Landing(index: shown.count + i, landed: settled))
                    }
                    fold(lines)
                }
                .glassCard()
            }
            if step.status != nil, let page { statusRow(step, page) }
        }
    }

    @ViewBuilder private func fold(_ lines: ChangeLines) -> some View {
        if !lines.smaller.isEmpty {
            Button { withAnimation { showSmaller.toggle() } } label: {
                Text(showSmaller ? "Fold the smaller ones" : lines.foldWords).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(showSmaller ? "Open" : "Folded")
        }
    }

    private func mark(_ on: Bool) -> some View {
        Group {
            if on { Pic(.check, 18, color: Theme.onButton) } else { Image(systemName: "xmark").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.onButton) }
        }
        .frame(width: 32, height: 32).background(Circle().fill(Theme.button)).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func changeCard(_ l: ChangeLines.Line, _ page: ProjectStatus?, _ project: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title(l, page)).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(about(l, page)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            Menu { changeMenu(l, page, project) } label: { changeWord }.accessibilityLabel("Change: \(l.main.text)")
        }
        .glassCard()
    }

    private func actionCard(_ a: Settle.Act) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(said(a)).font(Theme.Pic.text).foregroundStyle(Theme.ink).strikethrough(dropped.contains(a.id)).fixedSize(horizontal: false, vertical: true)
            Text(dropped.contains(a.id) ? "Not kept" : when(a)).font(Theme.Pic.sub).foregroundStyle(nobody(a) ? Theme.warning : Theme.inkSecondary)
            Menu { actionMenu(a) } label: { changeWord }.accessibilityLabel("Change: \(a.item.text)")
        }
        .glassCard()
    }

    private var changeWord: some View { Text("Change").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 24).contentShape(Rectangle().inset(by: -10)) }

    private func nobody(_ a: Settle.Act) -> Bool { a.item.mine != true && (a.item.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    /// "Ravi will write the rollback plan", "You'll send the vendor list": who took what. The verb stays: "Ravi has a review" doesn't say he's to set it up (0.74).
    private func said(_ a: Settle.Act) -> String {
        let text = a.item.text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
        guard Tell.thing(a.item.text) != text, !nobody(a) else { return a.item.text }
        return (a.item.mine == true ? "You\u{2019}ll " : "\(MeetingBrief.first(a.item.owner ?? "")) will ") + Tell.lower(text)
    }

    private func when(_ a: Settle.Act) -> String {
        if nobody(a) { return "No owner heard yet" }
        let due = store.meeting(a.meetingID).flatMap { ActionDue.date(from: a.item.due, meetingDate: $0.startedAt) }
        return due.map { "Due \(TodayTalk.near($0, Date()))" } ?? (a.item.mine == true ? "Yours. No date" : "No date")
    }

    /// "Cutover moves to Jan 16" when only its day changed.
    private func title(_ l: ChangeLines.Line, _ page: ProjectStatus?) -> String { moved(l, page)?.title ?? l.main.text }

    private func moved(_ l: ChangeLines.Line, _ page: ProjectStatus?) -> (title: String, was: String)? {
        dates(l, page).map { ("\($0.name) moves to \(ShelfView.day($0.to))", "Was \(ShelfView.day($0.from))") }
    }

    private func dates(_ l: ChangeLines.Line, _ page: ProjectStatus?) -> (name: String, from: Date, to: Date, owner: String?)? {
        guard l.main.action == .update, l.main.kind == .milestone, let it = page?.items.first(where: { $0.id == l.main.itemID }), let before = it.previousText else { return nil }
        let name = ProjectLine.title(it.text)
        var old = it
        old.text = before
        guard name == ProjectLine.title(before), let to = MilestoneOrder.rows([it]).first?.due, let from = MilestoneOrder.rows([old]).first?.due else { return nil }
        return (name, from, to, it.roamOwner)
    }

    private func about(_ l: ChangeLines.Line, _ page: ProjectStatus?) -> String {
        let p = l.main
        var words = word(p)
        if p.action == .update, let was = page?.items.first(where: { $0.id == p.itemID })?.previousText { words = moved(l, page)?.was ?? "Was \(was)" }
        if source != meetingSource(p.meetingID) { words += ". \(p.meetingTitle), \(ShelfView.day(p.date))" }
        return words
    }

    @ViewBuilder private func changeMenu(_ l: ChangeLines.Line, _ page: ProjectStatus?, _ project: String) -> some View {
        Button("Not right") {
            guard let page else { return }
            store.changeProject("Not right: \(l.main.text)", from: page, to: StatusBook.reject(l, in: page))
            store.judged(not: 1)
        }
        if let item = page?.items.first(where: { $0.id == l.main.itemID }) { Button("What was said") { said = Said(item: item, project: project) } }
        if l.isOpenRisk { MoveRiskMenu(ids: l.all.compactMap(\.itemID), project: project) }
    }

    @ViewBuilder private func actionMenu(_ a: Settle.Act) -> some View {
        Button(dropped.contains(a.id) ? "Keep it" : "Not an action") { if dropped.contains(a.id) { dropped.remove(a.id) } else { dropped.insert(a.id) } }
        Button("Who, when or wording") { editing = a }
    }

    /// "How is Orion doing?": the suggested answer is marked. Answering it is its own tap.
    private func statusRow(_ step: Settle.Step, _ page: ProjectStatus) -> some View {
        let new = step.status?.newLevel ?? page.level
        return VStack(alignment: .leading, spacing: 10) {
            Text("How is \(page.name) doing?").font(Theme.Pic.say).foregroundStyle(Theme.ink)
            if let why = step.status?.heard, !why.isEmpty { Text(why).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            FlowButtons { levels(step, page, new) }
        }
    }

    @ViewBuilder private func levels(_ step: Settle.Step, _ page: ProjectStatus, _ new: ProjectStatus.Level) -> some View {
        ForEach([ProjectStatus.Level.onTrack, .atRisk, .offTrack], id: \.self) { l in
            Button { answer(l, step, page) } label: { LevelShape(level: l) }
                .buttonStyle(SmallButtonStyle(primary: false))
                .overlay { if l == new { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.pink, lineWidth: 2.5) } }
                .accessibilityHint(l == new ? "What Jonas suggests" : "")
        }
    }

    private func answer(_ l: ProjectStatus.Level, _ step: Settle.Step, _ page: ProjectStatus) {
        guard let p = step.status else { return }
        store.answerStatus(l, p, page)
        TubeDrums.play(.right)
        if step.others.isEmpty && step.actions.isEmpty { finished.append(page.name) }
    }

    /// The writer's own words behind what was found, to mark in the original.
    private func marks(_ m: Meeting) -> [String] {
        store.projects.flatMap { p in p.proposals.filter { $0.meetingID == m.id }.compactMap(\.heard) + p.items.flatMap { $0.sources.filter { $0.meetingID == m.id }.compactMap(\.heard) } }
    }

    private func meetingSource(_ id: UUID) -> Settle.Source { .meeting(id) }

    private func word(_ p: ProjectStatus.Proposal) -> String {
        switch (p.action, p.kind) {
        case (.close, .risk): return "No longer a risk"
        case (.close, _): return "Done"
        case (.again, _): return "Said again"
        case (.update, .milestone): return "Date or wording changed"
        case (.update, _): return "Changed"
        case (_, .decision): return "Decided"
        case (_, .milestone): return "New date"
        case (_, .risk): return "New risk"
        case (_, .ask): return "Asked for"
        default: return "New"
        }
    }

    private var summary: some View {
        DisclosureGroup(isExpanded: $showSummary) {
            ReadingText(meeting?.summary ?? "")
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        } label: { Text("The whole summary").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44) }
        .tint(Theme.inkSecondary)
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var end: some View {
        let tell = people
        if !tell.isEmpty {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                let current = finished.isEmpty ? "That\u{2019}s everything" : "\(NextStep.list(finished)) \(finished.count == 1 ? "is" : "are") up to date"
                if telling {
                    Text(current).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    BigTitle(TellList.title(untold.count), wide: wide)
                } else { BigTitle(current, wide: wide) }
            }
            if telling { TellList(people: tell, opened: $opened, skip: { skipped.insert($0) }, wide: wide) }
            else {
                // Often there's nobody to tell (0.36): the list opens only when it's wanted.
                Button { withAnimation(.easeOut(duration: 0.2)) { telling = true } } label: {
                    PicRow(title: tell.count == 1 ? "Tell \(Tell.first(tell[0].who))" : "Tell people, \(tell.count)", detail: "Only if you want to") { Pic(.send, 22) } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Shows each person with the words ready").glassCard()
            }
        }
        if updating {
            PicWave().frame(height: 130)
            Text("Updating the projects this meeting was about. You can leave; the changes will be on Today.").font(Theme.callout).foregroundStyle(Theme.ink)
        } else {
            started
            let loose = store.nobodyHas(source)
            if !loose.isEmpty {
                DeskCard(title: loose.count == 1 ? "NOBODY HAS THIS YET" : "NOBODY HAS THESE \(loose.count) YET") {
                    ForEach(loose.prefix(6)) { a in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(a.item.text).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Menu("Give it to") {
                                Button("Me") { give(a, nil) }
                                ForEach(store.everyone, id: \.self) { n in Button(n) { give(a, n) } }
                                Divider()
                                Button("Not an action") { store.dismissAction(meetingID: a.meetingID, actionID: a.item.id, reason: "discussion") }
                            }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).fixedSize()
                            .accessibilityLabel("Give \(a.item.text) to someone")
                        }
                    }
                    if loose.count > 6 { Text("\(loose.count - 6) more are in To check.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                }
            }
            if tell.isEmpty { VStack(alignment: .leading, spacing: 8) {
                Label(!loose.isEmpty ? (finished.isEmpty ? "No project changed" : "Almost done") : finished.isEmpty ? "Nothing to go through" : "That's everything",
                      systemImage: loose.isEmpty ? "checkmark.circle" : "person.crop.circle.badge.questionmark").font(Theme.title()).foregroundStyle(Theme.ink)
                Text(finished.isEmpty ? (meeting == nil ? "New changes show up here after your next meeting." : loose.isEmpty ? "No project changed and no action came out of this one." : "Only what nobody has is left.")
                     : "\(finished.joined(separator: ", ")) up to date.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                let ideas = (meeting?.actions ?? []).filter { $0.isMaybe && !$0.isDismissed && !$0.done }.count
                if ideas > 0 {
                    Text(ideas == 1 ? "1 idea nobody took on is in To check." : "\(ideas) ideas nobody took on are in To check.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            } }
        }
    }

    /// What Jonas wrote from this meeting (0.38): finished work, to send, change or drop.
    @ViewBuilder private var started: some View {
        if let id = meeting?.id {
            let made = store.work.started.filter { $0.meetingID == id && $0.state != .dropped && $0.madeAt > Date().addingTimeInterval(-86_400) && ($0.state == .waiting || !$0.isTicket || $0.outcome != nil) }
            if !made.isEmpty {
                Text(StartedPage.title(made.count)).font(Theme.Pic.item).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).padding(.top, 8)
                Text("Nothing has been sent.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                StartedList(items: made, wide: wide)
            } else if starter.working.contains(id) {
                HStack(spacing: 10) { ProgressView(); Text("Writing what comes next. You can leave; it will be on Today.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44)
            }
        }
    }

    private func give(_ a: Settle.Act, _ name: String?) {
        store.updateAction(meetingID: a.meetingID, actionID: a.item.id, label: "\(name ?? "You") \(name == nil ? "have" : "has") it", offer: false) { i in
            i.owner = name ?? "you"
            i.mine = name == nil
        }
        guard let name, let made = UndoCenter.shared.recent.first?.id else { return }
        let c = TellAfter.Change.gave(text: a.item.text, due: due(a), who: name, project: store.meeting(a.meetingID).flatMap { a.item.projects(in: $0).first } ?? "")
        touched["given", default: []].append(c)
        UndoCenter.shared.whenUndone(made) { touched["given"]?.removeAll { $0 == c } }
    }

    // MARK: Answering

    private func buttons(_ step: Settle.Step?, _ count: Int) -> some View {
        let page = step?.project.flatMap { store.project(named: $0) }
        return VStack(spacing: 6) {
            InlineUndo()
            if let step {
                if wide {
                    HStack(spacing: 9) {
                        if step.status != nil, let page {
                            Text("How is \(page.name) doing?").font(Theme.Pic.say).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                            levels(step, page, step.status?.newLevel ?? page.level)
                        } else { Spacer() }
                        Button("That\u{2019}s right") { right(step) }.buttonStyle(SmallButtonStyle(primary: true)).keyboardShortcut(.return, modifiers: [])
                    }
                } else {
                    Button { right(step) } label: { Text("That\u{2019}s right").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.return, modifiers: [])
                        .accessibilityHint(step.status == nil ? "" : "The status is answered by itself")
                }
                // Later skips this project; Stop here leaves the rest for Today. With one project they'd be the same, so there's one (0.31).
                HStack {
                    Button("Later") { next(step, finished: false) }.frame(minHeight: 44)
                    if count > 1 {
                        Spacer()
                        Text("\(count - 1) more after this").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        Spacer()
                        Button("Stop here") { if telling { TellLater.shared.add(untold) }; done() }.frame(minHeight: 44).accessibilityHint("The rest waits on Today")
                    }
                }
                .buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44)
            } else if wide, !people.isEmpty {
                HStack(spacing: 9) {
                    if telling, !untold.isEmpty {
                        Button("Ask me on Today") { TellLater.shared.add(untold); done() }
                            .buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44)
                    }
                    Spacer()
                    Button("Done", action: done).buttonStyle(SmallButtonStyle(primary: true)).keyboardShortcut(.return, modifiers: [])
                }
            } else {
                Button(action: done) { Text("Done").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                if telling, !untold.isEmpty {
                    Button("Ask me on Today") { TellLater.shared.add(untold); done() }
                        .buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, wide ? 44 : 18).padding(.top, 10).padding(.bottom, wide ? 14 : 4)
        .frame(maxWidth: 1140)
        .frame(maxWidth: .infinity)
        .background(Theme.ground)
    }

    private func right(_ step: Settle.Step) {
        let page = step.project.flatMap { store.project(named: $0) }
        let lines = ChangeLines(step.others, on: page)
        // Only what was in sight: folded lines wait for their own yes.
        let before = UndoCenter.shared.recent.first?.id
        let news = changes(step, lines, page)
        store.settle(step, lines: lines.first + (showSmaller ? lines.smaller : []), dropping: dropped)
        touched[step.id] = news
        next(step, finished: true)
        // Undone: the project is back to go through, not "up to date" (0.12.1).
        guard let made = UndoCenter.shared.recent.first?.id, made != before else { return }
        UndoCenter.shared.whenUndone(made) {
            withAnimation(.easeOut(duration: 0.25)) {
                passed.remove(step.id)
                touched[step.id] = nil
                finished.removeAll { $0 == (step.project ?? "Your actions") }
            }
        }
    }

    /// Dates that moved and work somebody has, out of what was in sight.
    private func changes(_ step: Settle.Step, _ lines: ChangeLines, _ page: ProjectStatus?) -> [TellAfter.Change] {
        let project = step.project ?? ""
        var out: [TellAfter.Change] = []
        for l in lines.first + (showSmaller ? lines.smaller : []) {
            guard let d = dates(l, page) else { continue }
            let open = store.keptMeetings.flatMap { m in (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe && $0.mine != true && $0.counts(toward: project, in: m) } }
            out.append(.moved(title: d.name, from: d.from, to: d.to, who: TellAfter.touched(owner: d.owner, project: page, actions: open), project: project))
        }
        for a in step.actions where !dropped.contains(a.id) && a.item.mine != true && !nobody(a) {
            out.append(.gave(text: a.item.text, due: due(a), who: a.item.owner ?? "", project: project))
        }
        return out
    }

    private func due(_ a: Settle.Act) -> Date? { store.meeting(a.meetingID).flatMap { ActionDue.date(from: a.item.due, meetingDate: $0.startedAt) } }

    private func next(_ step: Settle.Step, finished did: Bool) {
        withAnimation(.easeOut(duration: 0.25)) {
            passed.insert(step.id)
            if did { finished.append(step.project ?? "Your actions") }
            showSmaller = false
            settled = still || spoken
        }
        Platform.announce(did ? "Done" : "Left for later")
    }
}

/// A line that lands a moment after the one above it.
private struct Landing: ViewModifier {
    let index: Int
    let landed: Bool
    func body(content: Content) -> some View {
        content.opacity(landed ? 1 : 0).offset(y: landed ? 0 : -14)
            .animation(.easeOut(duration: 0.35).delay(Double(min(index, 8)) * 0.1), value: landed)
    }
}
