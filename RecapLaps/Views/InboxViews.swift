import SwiftUI

/// Everything meetings produced that needs a decision (`Inbox.sections`), one at a time, with a key for each choice.
///
/// Keys (0.9.2 fix: ⏎ M N E worked only sometimes). One handler on the whole Inbox reads every key,
/// whatever has focus, so nothing else takes them first:
/// - The list used to be a `List`: once clicked it held focus, and it took Return (open) and letters (jump to a row
///   starting with that letter) before the buttons' shortcuts saw them.
/// - Each shortcut sat inside `FlowButtons`, which builds its buttons twice (a row and a column, to see which fits),
///   so every key was registered twice and could go to the copy that isn't shown.
/// - Letters were matched exactly, so Caps Lock or Shift stopped them.
/// - After the edit sheet closed, nothing had focus.
struct DeskInboxView: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var selected: String?
    @State private var editing: EditTarget?
    @State private var noting: EditTarget?
    @State private var chatting: EditTarget?
    /// Folded sections the user opened, for as long as the Inbox is on screen.
    @State private var opened: Set<String> = []
    /// Projects whose smaller changes the user opened.
    @State private var smallerOpen: Set<String> = []
    /// Projects whose folded changes stay folded once the ones above them are answered.
    @State private var keepFolded: Set<String> = []
    /// What was said around the action showing, found on the device by its wording; empty when nothing is close enough.
    @State private var said: (action: UUID, text: String)?
    @FocusState private var keysFocused: Bool

    struct EditTarget: Identifiable { var id: UUID { item.id }; let item: ActionItem; let meetingID: UUID }

    private func split(_ name: String, _ changes: [ProjectStatus.Proposal]) -> ChangeLines {
        ChangeLines(changes, on: store.project(named: name), keepFolded: keepFolded.contains(name))
    }

    private func isOpen(_ s: Inbox.Section) -> Bool { !s.foldable || opened.contains(s.id) }

    var body: some View {
        let all = store.inbox
        // The keys move through what shows; a folded section is passed over until it's opened.
        let flat = all.filter(isOpen).flatMap(\.entries)
        let current = flat.first(where: { $0.id == selected }) ?? flat.first
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        deskTitle("Inbox", headline(all))
                        InboxPrompts()
                        ForEach(all) { s in section(s, current: current?.id) }
                    }
                    .padding(20)
                }
                .onChange(of: selected) { _, id in if let id { withAnimation { proxy.scrollTo(id) } } }
            }
            .frame(minWidth: 300, idealWidth: 400, maxWidth: 460)
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
            ScrollView {
                Group {
                    if let e = current {
                        detail(e, index: (flat.firstIndex(of: e) ?? 0) + 1, of: flat.count, next: next(after: e, in: flat))
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(all.isEmpty ? "All decided" : "Nothing needs you").font(Theme.title()).foregroundStyle(Theme.ink)
                            Text(all.isEmpty ? "Every action and status change from your recent meetings has a place. New ones arrive here after each summary."
                                    : "Open a section on the left to go through the rest.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 720, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        }
        // A click anywhere in the Inbox gives the keys back to it (the sidebar list would otherwise keep them).
        .simultaneousGesture(TapGesture().onEnded { keysFocused = true })
        .focusable()
        .focusEffectDisabled()
        .focused($keysFocused)
        .defaultFocus($keysFocused, true)
        .onKeyPress(phases: .down) { press in
            // ⌘, ⌃ and ⌥ combinations belong to the menus, not to the Inbox (Fable review).
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            guard editing == nil, noting == nil, chatting == nil, store.coverQuestion == nil, let key = InboxKey(characters: press.characters, key: press.key) else { return .ignored }
            return handle(key, flat: flat) ? .handled : .ignored
        }
        .screenBackground()
        .deskPageTitle("Inbox")
        .onAppear { if selected == nil { selected = flat.first?.id } }
        // A moment after arriving, so the sidebar list the user just clicked lets go of the keyboard (Fable review).
        .task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            keysFocused = true
        }
        .onChange(of: flat.count) { _, _ in keysFocused = true }
        .onChange(of: editing == nil) { _, closed in if closed { keysFocused = true } }
        .disabled(editing != nil)
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
        .sheet(item: $noting) { t in NoteSheet(action: t.item, meetingID: t.meetingID, moves: t.item.isMaybe).environmentObject(store).sheetStyle() }
        .sheet(item: $chatting) { t in
            ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id })
                .environmentObject(store).sheetStyle()
        }
        .sheet(item: $editing) { t in ActionEditSheet(item: t.item, meetingID: t.meetingID).environmentObject(store).sheetStyle() }
    }

    private func headline(_ all: [Inbox.Section]) -> String {
        if all.isEmpty { return "Nothing to decide" }
        let need = Inbox.needYou(all)
        let first = need == 0 ? "Nothing needs you now." : Inbox.needWords(need) + "."
        let rest = all.contains { $0.kind != .yours && $0.kind != .projects }
        return rest ? first + " The rest can wait." : first
    }

    @ViewBuilder private func section(_ s: Inbox.Section, current: String?) -> some View {
        let count = s.entries.count
        let words = "\(s.title.uppercased()) · \(count)\(s.kind == .projects ? (count == 1 ? " PROJECT" : " PROJECTS") : "")"
        VStack(alignment: .leading, spacing: 8) {
            if s.foldable {
                Button {
                    if opened.contains(s.id) { opened.remove(s.id) } else { opened.insert(s.id) }
                    keysFocused = true
                } label: {
                    HStack {
                        Text(words).sectionLabel()
                        Spacer()
                        Image(systemName: isOpen(s) ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(s.title), \(count)")
                .accessibilityValue(isOpen(s) ? "Open" : "Folded")
                .accessibilityAddTraits(.isHeader)
            } else {
                Text(words).sectionLabel().accessibilityAddTraits(.isHeader)
            }
            if isOpen(s) {
                ForEach(s.groups) { g in
                    if !g.title.isEmpty {
                        Text(g.title + (g.date.map { " · " + $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""))
                            .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                            .padding(.top, 4)
                    }
                    // Lazy, so a long list of ideas draws only what shows.
                    LazyVStack(spacing: 0) {
                        ForEach(g.entries) { e in
                            row(e, isCurrent: e.id == current).id(e.id)
                            if e.id != g.entries.last?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                        }
                    }
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
            }
        }
    }

    /// The small line under an entry: where it came from, who has it, when it's due.
    private func subline(_ e: Inbox.Entry) -> String? {
        switch e {
        case .action(let mid, let a):
            // A Maybe's meeting is the heading above it.
            return [a.mine == true ? nil : a.owner, a.isMaybe ? nil : store.meeting(mid)?.title, a.due].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .project(let name, let changes): return Inbox.changeLine(split(name, changes))
        case .jira(let n): return n.problem
        }
    }

    private func row(_ e: Inbox.Entry, isCurrent: Bool) -> some View {
        Button {
            selected = e.id
            keysFocused = true
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.text).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(3).multilineTextAlignment(.leading)
                    if let line = subline(e), !line.isEmpty {
                        Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if case .project(let name, let changes) = e {
                    let n = split(name, changes).count
                    Text("\(n)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .accessibilityLabel(n == 1 ? "1 change" : "\(n) changes")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(isCurrent ? Theme.hairline : Theme.surface)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func next(after e: Inbox.Entry, in flat: [Inbox.Entry]) -> String? {
        guard let i = flat.firstIndex(of: e) else { return nil }
        if i + 1 < flat.count { return flat[i + 1].id }
        return i > 0 ? flat[i - 1].id : nil
    }

    /// One key on the entry showing. Returns false when the key means nothing for it.
    private func handle(_ key: InboxKey, flat: [Inbox.Entry]) -> Bool {
        guard let e = flat.first(where: { $0.id == selected }) ?? flat.first else { return false }
        let i = flat.firstIndex(of: e) ?? 0
        switch key {
        case .up:
            guard i > 0 else { return true }
            selected = flat[i - 1].id
            return true
        case .down:
            guard i + 1 < flat.count else { return true }
            selected = flat[i + 1].id
            return true
        default:
            return perform(key, on: e, next: next(after: e, in: flat))
        }
    }

    /// What each choice does; the buttons and the keys both come here.
    @discardableResult
    private func perform(_ key: InboxKey, on e: Inbox.Entry, next: String?) -> Bool {
        switch (e, key) {
        case (.action(_, let a), .keep):
            store.decide([a.id], label: "Kept: \(a.text)")
        case (.action(let mid, let a), .done):
            // Already finished by the time it's reviewed: ticked done, with the usual Undo.
            store.setAction(meetingID: mid, actionID: a.id, done: true)
            store.decide([a.id], label: "Done: \(a.text)")
            Platform.announce("Done")
        case (.action(let mid, let a), .maybe):
            store.updateAction(meetingID: mid, actionID: a.id, label: a.isMaybe ? "Moved to Actions" : "Moved to Maybe") {
                $0.kind = a.isMaybe ? "action" : "maybe"
            }
            store.decide([a.id], label: "Decided: \(UndoWords.short(a.text))")
        case (.action(let mid, let a), .mine):
            store.updateAction(meetingID: mid, actionID: a.id, label: a.mine == true ? "Not mine" : "This is mine") {
                $0.mine = !(a.mine == true)
                if a.mine == true { $0.owner = SharedOwner.without(AppSettings.userName, $0.owner, people: store.people) }
            }
            store.decide([a.id], label: "Decided: \(UndoWords.short(a.text))")
        case (.action(let mid, let a), .notAction):
            store.dismissAction(meetingID: mid, actionID: a.id, reason: "discussion")
        case (.action(let mid, let a), .edit):
            editing = EditTarget(item: a, meetingID: mid)
            return true   // stays on this one
        case (.project(let name, let changes), .keep):
            guard let page = store.project(named: name) else { return false }
            // Only the lines in sight: folded ones wait for their own yes.
            let lines = split(name, changes)
            let yes = together(lines.first, on: page)
            guard !yes.isEmpty else { return false }
            store.confirmLines(page, yes)
            Platform.announce("\(yes.count) confirmed")
            // A status the user set themselves still waits for its own answer: stay on the project.
            if yes.count < lines.first.count { keysFocused = true; return true }
            // Folded changes wait too, but the next ⏎ belongs to the next project.
            if !lines.smaller.isEmpty { keepFolded.insert(name) }
        case (.project(let name, let changes), .notAction):
            // By key only when there's no doubt which line is meant.
            let lines = split(name, changes)
            guard lines.count == 1, let l = lines.first.first else { return false }
            act(name, l, confirm: false)
        case (.jira(let n), .keep):
            // The question goes where it will be asked: the project's questions, or the clipboard when it has no page.
            if let page = n.page {
                store.addQuestion(n.question, toProject: page)
                Platform.announce("Added to \(page) questions")
            } else {
                Platform.pasteboardString = n.question
                Platform.announce("Question copied")
            }
            store.jiraSnooze(n.id)
        case (.jira(let n), .notAction):
            store.jiraSnooze(n.id)
        case (.jira(let n), .edit):
            push(.jiraItem(n.key))
            return true
        default:
            return false
        }
        selected = next
        keysFocused = true
        return true
    }

    @ViewBuilder private func detail(_ e: Inbox.Entry, index: Int, of total: Int, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(heading(e)) · \(index) OF \(total)").sectionLabel()
            switch e {
            case .action(let mid, let a):
                actionDetail(e, a, meetingID: mid, next: next)
            case .jira(let n):
                jiraDetail(e, n, next: next)
            case .project(let name, let changes):
                projectDetail(e, name: name, changes, next: next)
            }
            Text("↑ ↓ to move · every choice can be undone").font(Theme.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    private func heading(_ e: Inbox.Entry) -> String {
        switch e {
        case .action(_, let a): return a.isMaybe ? "MAYBE" : a.mine == true ? "YOUR ACTION" : "ACTION"
        case .project: return "PROJECT CHANGES"
        case .jira: return "JIRA"
        }
    }

    /// What one "Looks right: all" covers: never the AI's status over one the user set.
    private func together(_ lines: [ChangeLines.Line], on page: ProjectStatus?) -> [ChangeLines.Line] {
        let ids = StatusBook.together(lines.map(\.main), on: page)
        return lines.filter { ids.contains($0.id) }
    }

    private func projectDetail(_ e: Inbox.Entry, name: String, _ changes: [ProjectStatus.Proposal], next: String?) -> some View {
        let page = store.project(named: name)
        let lines = split(name, changes)
        let covered = together(lines.first, on: page)
        let all = covered.count
        let meetings = Set(changes.map(\.meetingID)).count
        let open = smallerOpen.contains(name)
        return VStack(alignment: .leading, spacing: 14) {
            Text(name).font(Theme.title()).foregroundStyle(Theme.ink)
            if let from = changes.first {
                Text(meetings == 1 ? "\(from.meetingTitle), \(from.date.formatted(date: .abbreviated, time: .omitted))" : "From \(meetings) meetings")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if all > 1 {
                Button { perform(.keep, on: e, next: next) } label: {
                    Text(lines.smaller.isEmpty ? "Looks right: all \(all)  ⏎" : "Looks right: these \(all)  ⏎")
                        .accessibilityLabel(lines.smaller.isEmpty ? "Looks right: all \(all)" : "Looks right: these \(all)")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            if !lines.first.isEmpty {
                changeCard(lines.first, name: name, page: page, meetings: meetings, last: lines.count == 1, enter: all == 1 ? covered.first?.id : nil,
                           x: lines.count == 1, next: next)
            }
            if !lines.smaller.isEmpty {
                Button {
                    if open { smallerOpen.remove(name) } else { smallerOpen.insert(name) }
                    keysFocused = true
                } label: {
                    HStack {
                        Text(lines.foldWords).multilineTextAlignment(.leading).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: open ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "Open" : "Folded")
                if open {
                    changeCard(lines.smaller, name: name, page: page, meetings: meetings, last: lines.count == 1, enter: nil, x: false, next: next)
                    // After the lines, so they've gone past before one tap covers them.
                    Button(lines.smaller.count == 1 ? "Looks right: this one" : "Looks right: these \(lines.smaller.count)") {
                        guard let page else { return }
                        store.confirmLines(page, lines.smaller)
                        if lines.first.isEmpty { selected = next }
                        Platform.announce("\(lines.smaller.count) confirmed")
                        keysFocused = true
                    }
                    .buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }

    /// `last`: answering this line finishes the project; `enter`: the line ⏎ answers; `x`: whether X answers it.
    private func changeCard(_ lines: [ChangeLines.Line], name: String, page: ProjectStatus?, meetings: Int, last: Bool, enter: UUID?,
                            x: Bool, next: String?) -> some View {
        DeskCard {
            ForEach(lines) { l in
                let p = l.main
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.label).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                    Text(p.text).font(Theme.callout).foregroundStyle(Theme.ink)
                    if let h = p.heard, !h.isEmpty {
                        // A status comes with the AI's own reason; the other lines quote the meeting's record.
                        Text(p.action == .status ? "Why: \(h)" : "\u{201C}\(h)\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    if meetings > 1 {
                        Text("\(p.meetingTitle), \(p.date.formatted(date: .abbreviated, time: .omitted))")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    ForEach(l.also) { o in
                        Text("Also \(o.meetingTitle), \(o.date.formatted(date: .abbreviated, time: .omitted)): \(o.text)")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    if p.action == .status, page?.levelSetByUser == true {
                        Text("You set this project's status yourself. Looks right uses the AI's instead.")
                            .font(Theme.caption).foregroundStyle(Theme.warning)
                    }
                    HStack(spacing: 8) {
                        Button(l.id == enter ? "Looks right  ⏎" : "Looks right") { answer(name, l, confirm: true, last: last, next: next) }
                            .buttonStyle(SmallButtonStyle(primary: false))
                            .accessibilityLabel("Looks right: \(p.text)")
                        Button(x ? "Not right  X" : "Not right") { answer(name, l, confirm: false, last: last, next: next) }
                            .buttonStyle(SmallButtonStyle(primary: false))
                            .accessibilityLabel("Not right: \(p.text)")
                    }
                    if l.isOpenRisk {
                        MoveRiskMenu(ids: l.all.compactMap(\.itemID), project: name)
                            .font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                }
                .padding(.vertical, 6)
                if l.id != lines.last?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
            }
        }
    }

    /// One line of a project's changes. The project stays open until its last line is answered.
    private func answer(_ name: String, _ l: ChangeLines.Line, confirm: Bool, last: Bool, next: String?) {
        // Folded changes don't move up under the finger as the ones above them are answered.
        if let page = store.project(named: name), !split(name, page.proposals).smaller.isEmpty { keepFolded.insert(name) }
        act(name, l, confirm: confirm)
        if last { selected = next }
        keysFocused = true
    }

    private func actionDetail(_ e: Inbox.Entry, _ a: ActionItem, meetingID: UUID, next: String?) -> some View {
        let m = store.meeting(meetingID)
        let r = RankedActions(store: store, mineOnly: false)
        let due = m.flatMap { ActionDue.date(from: a.due, meetingDate: $0.startedAt) }
        return VStack(alignment: .leading, spacing: 14) {
            ReadingText(a.text, .title)
            HStack(spacing: 8) {
                DueBadge(due: due)
                Text((ActionSize(words: a.size) ?? ActionSize.guess(a.text)).words).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                Text(a.mine == true ? "Yours" : "Owner: \(a.owner ?? "unknown")").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if let m {
                DeskCard(title: "FROM") {
                    Button { push(.meeting(m.id)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(m.startedAt.formatted(date: .abbreviated, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let said, said.action == a.id {
                DeskCard(title: "SAID AROUND THEN") {
                    Text(said.text).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(6).textSelection(.enabled)
                }
            }
            let notes = store.notes(on: a.id)
            if !notes.isEmpty { DeskCard(title: "YOUR NOTE") { ForEach(notes) { NoteRow(note: $0) } } }
            if let h = store.handoffs.first(where: { $0.id == a.id }) {
                DeskCard(title: "UNDER WAY") {
                    Text(h.words).font(Theme.callout).foregroundStyle(Theme.ink)
                    Button("Open the draft") { chatting = EditTarget(item: a, meetingID: meetingID) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            } else if !a.isMaybe, NextStep.needsMeeting(a.text) {
                ScheduleView(item: a, meetingID: meetingID).id(a.id)
            } else if !a.isMaybe, a.mine != true, (a.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                WhoToAskCard(item: a, meetingID: meetingID) { push(.area($0)) }
            }
            if let row = r.rows[a.id], r.list.contains(a.id) {
                DeskCard(title: "WHERE IT GOES") {
                    Text("Ranked \(r.listRank(a.id)) of \(r.list.count) · \(r.quadrant(a.id).words)").font(Theme.callout).foregroundStyle(Theme.ink)
                    Text(ActionRank.reason(row.input)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            } else if a.isMaybe {
                DeskCard(title: "WHERE IT GOES") {
                    Text("Maybe: an idea nobody took on. Keep it there, or move it to Actions.").font(Theme.callout).foregroundStyle(Theme.ink)
                }
            }
            // Two even columns: every choice is as easy to hit as the next (0.9.8).
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                Button { perform(.keep, on: e, next: next) } label: { Text(a.isMaybe ? "Keep in Maybe  ⏎" : "Looks right  ⏎").frame(maxWidth: .infinity).accessibilityLabel(a.isMaybe ? "Keep in Maybe" : "Looks right") }
                    .buttonStyle(PrimaryButtonStyle())
                Button { perform(.done, on: e, next: next) } label: { Text("Done  D").accessibilityLabel("Done") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { perform(.maybe, on: e, next: next) } label: {
                    Text(a.isMaybe ? "To Actions  M" : "Maybe  M").accessibilityLabel(a.isMaybe ? "To Actions" : "Maybe")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { perform(.mine, on: e, next: next) } label: {
                    Text(a.mine == true ? "Not mine  N" : "Mine  N").accessibilityLabel(a.mine == true ? "Not mine" : "Mine")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Not an action  X").accessibilityLabel("Not an action") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { perform(.edit, on: e, next: next) } label: { Text("Edit  E").accessibilityLabel("Edit") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            Button { noting = EditTarget(item: a, meetingID: meetingID) } label: { Label("Add a note", systemImage: "note.text.badge.plus") }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        }
        .task(id: a.id) {
            guard let m else { return }
            let text = a.originalText ?? a.text
            let lines = await Task.detached { HeardContext.window(m, heard: text, before: 1, after: 1).lines }.value
            guard !Task.isCancelled else { return }
            said = nil
            if !lines.isEmpty { said = (action: a.id, text: lines.map(\.text).joined(separator: " ")) }
        }
    }

    private func act(_ project: String, _ l: ChangeLines.Line, confirm: Bool) {
        guard let s = store.project(named: project) else { return }
        store.changeProject(confirm ? "Confirmed: \(l.main.text)" : "Put back: \(l.main.text)", from: s,
                            to: confirm ? StatusBook.confirm(l, in: s) : StatusBook.reject(l, in: s))
        store.judged(kept: confirm ? 1 : 0, not: confirm ? 0 : 1)
        Platform.announce(confirm ? "Confirmed" : "Put back")
    }

    private func jiraDetail(_ e: Inbox.Entry, _ n: JiraNudge, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(n.problem).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.warning)
            (store.jira.keyText(n.key) + Text(" \(n.summary)")).font(Theme.title()).foregroundStyle(Theme.ink)
            Text(n.detail).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            DeskCard(title: "ASK") { Text(n.question).font(Theme.callout).foregroundStyle(Theme.ink) }
            FlowButtons {
                Button { perform(.keep, on: e, next: next) } label: {
                    Text(n.page.map { "Add to \($0) questions  ⏎" } ?? "Copy the question  ⏎")
                        .accessibilityLabel(n.page.map { "Add to \($0) questions" } ?? "Copy the question")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Not now  X").accessibilityLabel("Not now") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Hides this until your next import")
                Button { perform(.edit, on: e, next: next) } label: { Text("Open \(n.key)  E").accessibilityLabel("Open \(n.key)") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

}

/// The Inbox's keys, read the same with Caps Lock or Shift on.
enum InboxKey: Equatable {
    case keep, done, maybe, mine, notAction, edit, up, down

    init?(characters: String, key: KeyEquivalent) {
        if key == .return || key == .init("\r") || characters == "\r" || characters == "\n" { self = .keep; return }
        if key == .upArrow { self = .up; return }
        if key == .downArrow { self = .down; return }
        switch characters.lowercased() {
        case "d": self = .done
        case "m": self = .maybe
        case "n": self = .mine
        case "x": self = .notAction
        case "e": self = .edit
        default: return nil
        }
    }
}
