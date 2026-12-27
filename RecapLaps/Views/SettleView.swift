import SwiftUI

/// The settling (0.12): the voices of a meeting run together into one line, the project's line, and what changed lands on it. One project
/// at a time, one "That's right". Used when a meeting ends and for whatever waits on Today. Nothing here is decided without a tap, and
/// Later leaves everything where it is.
struct SettleView: View {
    let source: Settle.Source
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var summaries = SummaryState.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @State private var settled = false
    /// Steps answered or left for later here, so one that comes back with folded changes isn't asked twice.
    @State private var passed: Set<String> = []
    @State private var finished: [String] = []
    @State private var dropped: Set<UUID> = []
    @State private var showSmaller = false
    @State private var showSummary = false
    @State private var setting: ProjectStatus?
    @State private var editing: Settle.Act?
    @State private var said: Said?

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
            if case .meeting = source, meeting?.summary == nil { writing } else { ready }
        }
        .screenBackground()
        .sheet(item: $setting) { SetStatusSheet(status: $0).environmentObject(store).sheetStyle() }
        .sheet(item: $editing) { ActionEditSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
        .sheet(item: $said) { HeardContextSheet(item: $0.item, project: $0.project).environmentObject(store).sheetStyle() }
    }

    // MARK: Before the words are in

    private var writing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(meeting?.title ?? "").font(Theme.title()).foregroundStyle(Theme.ink)
            if let meeting { VoicesRow(meeting: meeting) }
            if let id = meeting?.id, let why = summaries.failed[id] {
                SummaryFailed(meetingID: id, why: why)
                Spacer()
            } else if Keychain.readAPIKey() == nil {
                Text("Add your Claude key in Settings to get a summary. The meeting is saved.").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer()
            } else {
                Spacer()
                JonasWave(mood: .thinking).frame(height: 220)
                Text("Working out what changed").font(Theme.heading()).foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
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
            VStack(alignment: .leading, spacing: 18) {
                if let meeting { VoicesRow(meeting: meeting) }
                if let step { page(step) } else { end }
                if meeting?.summary != nil { summary }
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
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
        VStack(alignment: .leading, spacing: 4) {
            Text(meeting?.title ?? "WHAT CHANGED").sectionLabel()
            Text(step.project ?? "Not about one project").font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
        }
        if let name = step.project {
            // The voices run into one line, and the line is the project's.
            ZStack {
                if !settled {
                    JonasWave(mood: .thinking).frame(height: 120).transition(.asymmetric(insertion: .identity, removal: .modifier(active: Squash(height: 0.03), identity: Squash(height: 1)).combined(with: .opacity)))
                }
                ProjectLineView(line: store.line(for: name)).opacity(settled ? 1 : 0)
            }
            .frame(minHeight: 96)
        }
        if let p = step.status, let page { statusQuestion(p, page, last: step.others.isEmpty && step.actions.isEmpty) }
        if !lines.first.isEmpty || !lines.smaller.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.first.enumerated()), id: \.element.id) { i, l in
                    change(l, on: page, project: step.project ?? "").modifier(Landing(index: i, landed: settled))
                }
                if !lines.smaller.isEmpty {
                    Button { withAnimation { showSmaller.toggle() } } label: {
                        HStack {
                            Text(lines.foldWords).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: showSmaller ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showSmaller ? "Open" : "Folded")
                    if showSmaller { ForEach(lines.smaller) { change($0, on: page, project: step.project ?? "") } }
                }
            }
            .glassCard()
        }
        if !step.actions.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("WHO DOES WHAT").sectionLabel().padding(.bottom, 4)
                ForEach(Array(step.actions.enumerated()), id: \.element.id) { i, a in
                    action(a).modifier(Landing(index: lines.first.count + i, landed: settled))
                }
            }
            .glassCard()
        }
    }

    /// The status is the line others act on, so it's asked by itself.
    private func statusQuestion(_ p: ProjectStatus.Proposal, _ page: ProjectStatus, last: Bool) -> some View {
        let new = p.newLevel ?? page.level
        let was = page.levelSetByUser == true ? page.level : (p.previousLevel ?? .unknown)
        return VStack(alignment: .leading, spacing: 10) {
            Text(new == was || was == .unknown ? "Is \(page.name) \(new.words.lowercased())?" : "Jonas suggests \(new.words.lowercased()). It was \(was.words.lowercased()).")
                .font(Theme.heading()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if let why = p.heard, !why.isEmpty { Text(why).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            FlowButtons {
                Button("Yes, \(new.words.lowercased())") {
                    store.changeProject("Status: \(new.words)", from: page, to: StatusBook.confirm(p.id, in: page))
                    TubeDrums.play(.right)
                    if last { finished.append(page.name) }
                }
                .buttonStyle(SmallButtonStyle(primary: true))
                if new != was, was != .unknown {
                    Button("Keep \(was.words.lowercased())") {
                        store.changeProject("Kept \(was.words)", from: page, to: StatusBook.reject(p.id, in: page))
                        if last { finished.append(page.name) }
                    }
                    .buttonStyle(SmallButtonStyle(primary: false))
                }
                Button("Something else") { setting = page }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .glassCard(highlight: Theme.line)
    }

    private func change(_ l: ChangeLines.Line, on page: ProjectStatus?, project: String) -> some View {
        let p = l.main
        let item = page?.items.first { $0.id == p.itemID }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol(p)).font(Theme.icon).foregroundStyle(p.kind == .risk && p.action != .close ? Theme.warning : Theme.accentText)
                .frame(width: 24, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(word(p)).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                Text(p.text).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if p.action == .update, let was = item?.previousText { Text("was \(was)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                if source != meetingSource(p.meetingID) {
                    Text("\(p.meetingTitle), \(ShelfView.day(p.date))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Menu {
                Button("Not right") {
                    guard let page else { return }
                    store.changeProject("Not right: \(p.text)", from: page, to: StatusBook.reject(l, in: page))
                    store.judged(not: 1)
                }
                if let item { Button("What was said") { said = Said(item: item, project: project) } }
                if l.isOpenRisk { MoveRiskMenu(ids: l.all.compactMap(\.itemID), project: project) }
            } label: {
                Text("Change").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Change: \(p.text)")
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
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

    private func symbol(_ p: ProjectStatus.Proposal) -> String {
        if p.action == .close { return "checkmark.circle" }
        switch p.kind {
        case .decision: return "checkmark.seal"
        case .milestone: return "calendar"
        case .risk: return "exclamationmark.triangle"
        case .ask: return "hand.raised"
        case nil: return "circle"
        }
    }

    private func action(_ a: Settle.Act) -> some View {
        let off = dropped.contains(a.id)
        let who = [a.item.mine == true ? "You" : a.item.owner ?? "Nobody yet", a.item.due.map { "by \($0)" }].compactMap { $0 }.joined(separator: ", ")
        return HStack(alignment: .top, spacing: 10) {
            Button { if off { dropped.remove(a.id) } else { dropped.insert(a.id) } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: off ? "square" : "checkmark.square.fill").font(Theme.icon)
                        .foregroundStyle(off ? Theme.inkSecondary : Theme.accentText).frame(width: 24, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.item.text).font(Theme.callout).foregroundStyle(off ? Theme.inkSecondary : Theme.ink).strikethrough(off)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text(who).font(Theme.caption).foregroundStyle(a.item.mine == true ? Theme.accentText : Theme.inkSecondary)
                    }
                    .padding(.vertical, 8)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(off ? "Not kept" : "Kept")
            .accessibilityHint("Keeps or drops this action")
            Button { editing = a } label: {
                Text("Change").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change: \(a.item.text)")
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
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
        if updating {
            JonasWave(mood: .thinking).frame(height: 160)
            Text("Updating the projects this meeting was about. You can leave; the changes will be on Today.").font(Theme.callout).foregroundStyle(Theme.ink)
        } else {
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
            VStack(alignment: .leading, spacing: 8) {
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
            }
        }
    }

    private func give(_ a: Settle.Act, _ name: String?) {
        store.updateAction(meetingID: a.meetingID, actionID: a.item.id, label: "\(name ?? "You") \(name == nil ? "have" : "has") it") { i in
            i.owner = name ?? "you"
            i.mine = name == nil
        }
    }

    // MARK: Answering

    private func buttons(_ step: Settle.Step?, _ count: Int) -> some View {
        VStack(spacing: 6) {
            InlineUndo()
            if let step {
                Button { right(step) } label: { Text(count > 1 ? "That's right, next" : "That's right").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityHint(step.status == nil ? "" : "The status is answered by itself")
                HStack {
                    Button("Later") { next(step, finished: false) }
                    Spacer()
                    if count > 1 { Text("\(count) left").font(Theme.caption).foregroundStyle(Theme.inkSecondary); Spacer() }
                    Button("Close", action: done)
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            } else {
                Button(action: done) { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
    }

    private func right(_ step: Settle.Step) {
        let page = step.project.flatMap { store.project(named: $0) }
        let lines = ChangeLines(step.others, on: page)
        // Only what was in sight: folded lines wait for their own yes.
        let before = UndoCenter.shared.recent.first?.id
        store.settle(step, lines: lines.first + (showSmaller ? lines.smaller : []), dropping: dropped)
        next(step, finished: true)
        // Undone: the project is back to go through, not "up to date" (0.12.1).
        guard let made = UndoCenter.shared.recent.first?.id, made != before else { return }
        UndoCenter.shared.whenUndone(made) {
            withAnimation(.easeOut(duration: 0.25)) {
                passed.remove(step.id)
                finished.removeAll { $0 == (step.project ?? "Your actions") }
            }
        }
    }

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

/// The wave running down into a line.
private struct Squash: ViewModifier {
    let height: CGFloat
    func body(content: Content) -> some View { content.scaleEffect(x: 1, y: height) }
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
