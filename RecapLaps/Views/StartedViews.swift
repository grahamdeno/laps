import SwiftUI

extension Started.Kind {
    var symbol: String {
        switch self {
        case .ticket, .better, .there: return "list.bullet.rectangle"
        case .message: return "paperplane"
        case .meeting: return "calendar"
        }
    }
}

/// One piece of finished work (0.38): what it is, why, the whole draft, and what to do with it.
struct StartedCard: View {
    let item: Started
    /// Its own action's page: nothing else is around it.
    var bare = false
    /// On Today (0.76): the finished work itself, folded, and one wide button.
    var onToday = false
    var finished: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var starter = Starter.shared
    @State private var changing = false
    @State private var words = ""
    @State private var mail: OutgoingMail?
    @State private var put: CalendarPut?
    @State private var telling: Tell?
    @State private var askingEmail = false
    @State private var typed = ""
    @State private var notice: String?
    @State private var whole = false
    @FocusState private var typing: Bool

    private var busy: Bool { starter.working.contains(item.id) || item.actionID.map { starter.working.contains($0) } == true }

    var body: some View {
        Group { if onToday { today } else { card } }
        .mailing($mail, notice: { notice = $0 }, outcome: { said in
            if said == "Not sent" || said.hasPrefix("Mail couldn't") { notice = said + "."; return }
            store.finishStarted(item.id, said == "Sent" ? "Emailed to you" : said)
            finished()
        })
        .puttingOnCalendar($put) { said in
            if said.hasPrefix("Your calendar app") { notice = said + "."; return }
            store.finishStarted(item.id, said)
            finished()
        }
        .sheet(item: $telling) { t in
            TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle()
        }
        .alert("Your work email", isPresented: $askingEmail) {
            TextField("you@work.com", text: $typed).emailContent()
            Button("Continue") {
                let e = typed.trimmingCharacters(in: .whitespaces)
                guard e.contains("@") else { notice = "That doesn\u{2019}t look like an email address."; return }
                AppSettings.workEmail = e
                email()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It goes here, to you. It\u{2019}s kept on this \(Platform.deviceWord) only.") }
    }

    /// Folded to its first lines, with the rest a tap away.
    private var today: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(item.isTicket ? "I\u{2019}ve written the ticket." : item.kind == .meeting ? "I\u{2019}ve worked out the meeting." : "I\u{2019}ve written the message.").font(Theme.Pic.answer).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 0) {
                if whole { draft } else { draft.frame(maxHeight: 190, alignment: .top).clipped() }
                WordButton(whole ? "Show less" : "Read all of it") { withAnimation(.easeOut(duration: 0.2)) { whole.toggle() } }
            }
            if busy { HStack(spacing: 10) { ProgressView(); Text("Writing it again").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44) }
            else if changing { change } else {
                let to = item.draft?.to.first { !store.isMe($0) }
                if item.kind == .message, let to { WideButton("Right, open it for \(Tell.first(to))") { send(to) } }
                else if item.kind == .message { FlowButtons { Menu("Send to") { ForEach(store.everyone.filter { !store.isMe($0) }, id: \.self) { n in Button(n) { send(n) } } }.menuStyle(.button).buttonStyle(SmallButtonStyle(primary: true)) } }
                else { WideButton("Right, send it to me") { email() } }
                FlowButtons {
                    Button("Change it") { changing = true; typing = true }.buttonStyle(SmallButtonStyle(primary: false))
                    if item.kind == .meeting, let d = item.draft { Button("Put it on my calendar") { put = CalendarPut(d, addresses: d.to.filter { !store.isMe($0) }.compactMap { store.knowHow.address(for: $0) }) }.buttonStyle(SmallButtonStyle(primary: false)) }
                    Button("Drop it") { store.dropStarted(item.id); finished() }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("It isn\u{2019}t written again")
                }
            }
            if let p = notice ?? starter.problem[item.id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.pill).font(Theme.Pic.label).foregroundStyle(Theme.link).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Theme.selected))
            Text(item.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            let reason = [item.why, item.isTicket ? Started.proof(item.kind, exported: store.jira.isEmpty ? nil : store.jira.importedAt) : ""].filter { !$0.isEmpty }.joined(separator: " ")
            if !reason.isEmpty { Text(reason).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            draft
            if busy { HStack(spacing: 10) { ProgressView(); Text("Writing it again").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44) }
            else if changing { change } else { buttons }
            if let p = notice ?? starter.problem[item.id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
        .glassCard()
    }

    // MARK: The draft

    private func bold(_ t: String) -> Text { Text(t).font(Theme.Pic.subStrong).foregroundColor(Theme.ink) }
    private func plain(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }

    private var ticketParts: [ReadingPart] {
        var out = [ReadingPart(item.story, .subheadline)]
        if !item.doneWhen.isEmpty { out.append(ReadingPart("Done when", .subheadlineStrong, before: 10)) }
        for d in item.doneWhen { out.append(ReadingPart(d, .subheadline, before: 2, mark: "\u{2022}")) }
        return out
    }

    private var draft: some View {
        VStack(alignment: .leading, spacing: 10) {
            if item.kind == .there {
                bold("\(item.key ?? "") \(item.title)")
                if let i = item.key.flatMap({ store.jira.item($0) }) { Text([i.type, i.status, i.assignee].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            } else if item.isTicket {
                VStack(alignment: .leading, spacing: 2) {
                    bold(item.title)
                    Text(item.kind == .better ? "\(item.type ?? "Item") \(item.key ?? "")" : item.place).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                if let c = item.changes { VStack(alignment: .leading, spacing: 2) { bold("What changes"); plain(c) } }
                ReadingDoc(ticketParts)
            } else if let d = item.draft {
                if d.kind == .meeting {
                    VStack(alignment: .leading, spacing: 2) {
                        if !d.to.isEmpty { line("With", d.to.joined(separator: ", ")) }
                        if let l = d.length { line("For", l) }
                        if let p = d.purpose { line("Why", p) }
                    }
                    if let a = d.agenda, !a.isEmpty {
                        VStack(alignment: .leading, spacing: 2) { bold("Agenda"); ForEach(Array(a.enumerated()), id: \.offset) { n, t in plain("\(n + 1). \(t)") } }
                    }
                } else {
                    if !d.to.isEmpty { line("To", d.to.joined(separator: ", ")) }
                    ReadingText(d.body, .subheadline)
                }
            }
        }
        .textSelection(.enabled)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.ground))
    }

    private func line(_ label: String, _ t: String) -> some View {
        (bold(label + " ") + Text(t).font(Theme.Pic.sub).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: What to do with it

    private var buttons: some View {
        FlowButtons {
            switch item.kind {
            case .there:
                Button("Yes, that\u{2019}s it") { store.finishStarted(item.id, "Tracked in \(item.key ?? "Jira")"); finished() }.buttonStyle(SmallButtonStyle(primary: true))
                Button("No, not that one") { again() }.buttonStyle(SmallButtonStyle(primary: false))
            case .message:
                let to = item.draft?.to ?? []
                ForEach(to.prefix(2), id: \.self) { n in Button("Send to \(Tell.first(n))") { send(n) }.buttonStyle(SmallButtonStyle(primary: n == to.first)) }
                if to.isEmpty {
                    Menu("Send to") { ForEach(store.everyone.filter { !store.isMe($0) }, id: \.self) { n in Button(n) { send(n) } } }.menuStyle(.button).buttonStyle(SmallButtonStyle(primary: true))
                }
                rest
            default:
                if let d = item.draft, d.kind == .meeting {
                    Button("Put it on my calendar") { put = CalendarPut(d, addresses: d.to.filter { !store.isMe($0) }.compactMap { store.knowHow.address(for: $0) }) }.buttonStyle(SmallButtonStyle(primary: true))
                }
                Button("Email it to me") { email() }.buttonStyle(SmallButtonStyle(primary: item.isTicket))
                if item.kind == .better { Button("Not that one") { again() }.buttonStyle(SmallButtonStyle(primary: false)) }
                rest
            }
        }
    }

    @ViewBuilder private var rest: some View {
        Button("Change it") { changing = true; typing = true }.buttonStyle(SmallButtonStyle(primary: false))
        Button("Drop it") { store.dropStarted(item.id); finished() }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("It isn\u{2019}t written again")
    }

    private var change: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Say what to change", text: $words, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing)
                .submitLabel(.send).returnSends($words, rewrite)
                .padding(.horizontal, 15).padding(.vertical, 10).frame(minHeight: 52)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            FlowButtons {
                Button("Write it again", action: rewrite).buttonStyle(SmallButtonStyle(primary: true)).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") { changing = false }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
    }

    private func rewrite() {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !busy else { return }
        notice = nil
        Task { if await starter.change(item, w, store: store) { words = ""; changing = false; Platform.announce("Written again") } }
    }

    /// Not the item it found: look again without it.
    private func again() {
        guard let m = item.meetingID.flatMap({ store.meeting($0) }), let a = m.actions?.first(where: { $0.id == item.actionID }) else { store.dropStarted(item.id); finished(); return }
        Task { await starter.toJira(a, in: m, not: [item.key].compactMap { $0 }, store: store) }
    }

    private func send(_ n: String) {
        guard let d = item.draft else { return }
        var t = Tell(who: n, project: item.project ?? "", words: d.body, subject: d.subject)
        let id = item.id
        t.about = item.actionID
        t.done = { store.finishStarted(id, "Opened for \(Tell.first(n))"); finished() }
        telling = t
    }

    private func email() {
        guard !AppSettings.workEmail.isEmpty else { askingEmail = true; return }
        notice = nil
        let m: (subject: String, body: String)
        var files: [URL] = []
        if item.isTicket { m = item.ticketMail } else if let d = item.draft {
            let invite = d.to.compactMap { store.knowHow.address(for: $0) }
            let f = PutOnCalendar.file(d)
            files = f.files
            m = (d.mailSubject, f.note + (invite.isEmpty ? "" : "Invite (paste into the invite's To line):\n\(invite.joined(separator: "; "))\n\n") + d.meetingDetails)
        } else { return }
        mail = OutgoingMail(to: [AppSettings.workEmail], subject: m.subject, body: m.body, files: files)
    }
}

/// Everything Jonas wrote and the user hasn't answered: one open at a time on iPhone, the list beside the open one on iPad and Mac.
struct StartedList: View {
    let items: [Started]
    var wide = false
    @State private var openID: UUID?

    private var current: Started? { items.first { $0.id == openID } ?? items.first { $0.state == .waiting } }

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        row(s).padding(8).background { if current?.id == s.id { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.selected) } }
                    }
                }
                .glassCard().frame(maxWidth: 360)
                if let c = current { StartedCard(item: c).id(c.id) }
            }
        } else {
            ForEach(items) { s in
                if current?.id == s.id, s.state == .waiting { StartedCard(item: s) } else { row(s).glassCard() }
            }
        }
    }

    private func row(_ s: Started) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { openID = s.id } } label: {
            PicRow(title: s.title, detail: s.short) {
                Image(systemName: s.kind.symbol).font(Theme.callout).foregroundStyle(Theme.link).frame(width: 24)
            } end: { if s.state == .waiting { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(s.state == .waiting ? "Opens it" : "")
    }
}

/// "I started 4 things", from Today.
struct StartedPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    /// Kept while the page is open, so one that's answered stays in its place, marked.
    @State private var shown: [UUID] = []

    var body: some View {
        let waiting = store.waitingStarted.map(\.id), ids = shown + waiting.filter { !shown.contains($0) }
        let items = ids.compactMap { id in store.work.started.first { $0.id == id && $0.state != .dropped } }
        ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                BigTitle(StartedPage.title(items.count), wide: wide)
                Text(from(items)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                StartedList(items: items, wide: wide)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.vertical, 14)
            .frame(maxWidth: 1140, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground().deskPageTitle("Started for you")
        .onAppear { if shown.isEmpty { shown = waiting }; store.used("started") }
    }

    static func title(_ n: Int) -> String { n == 0 ? "Nothing is waiting" : n == 1 ? "I started 1 thing" : "I started \(n) things" }

    private func from(_ items: [Started]) -> String {
        let ids = Set(items.compactMap(\.meetingID)), one = ids.count == 1 ? ids.first.flatMap { store.meeting($0) } : nil
        return (items.isEmpty ? "New ones show up here after your next meeting." : one.map { "From \($0.title), \(ShelfView.day($0.startedAt)). " } ?? "") + (items.isEmpty ? "" : "Nothing has been sent.")
    }
}

/// Add to Jira on one action (0.38): finds the item that covers it, better words for one that nearly does, or writes a new one.
struct ToJiraSheet: View {
    let actionID: UUID
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var starter = Starter.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let m = store.meeting(meetingID), a = m?.actions?.first { $0.id == actionID }
        let found = store.work.started.last { $0.actionID == actionID && $0.isTicket && $0.state != .dropped }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let a { Text(a.text).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    if let found {
                        BigTitle(title(found))
                        StartedCard(item: found, bare: true) { dismiss() }
                        if found.state == .done { Button("Look again") { look() }.buttonStyle(SmallButtonStyle(primary: false)) }
                    } else if starter.working.contains(actionID) {
                        BigTitle(store.jira.isEmpty ? "Writing the ticket" : "Checking your Jira export")
                        JonasWave(mood: .thinking).frame(height: 150)
                    } else if let p = starter.problem[actionID] {
                        Text(p).font(Theme.callout).foregroundStyle(Theme.warning)
                        Button("Try again") { look() }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                    if store.jira.isEmpty { Text("Load a Jira export in Work, Jira, and I can check whether something already covers it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground().navigationTitle("Add to Jira").inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
        .task { if found == nil { look() } }
    }

    private func title(_ s: Started) -> String {
        if s.state == .done { return s.outcome ?? "It\u{2019}s in Jira" }
        switch s.kind {
        case .there: return "\(s.key ?? "One") already covers it"
        case .better: return "It belongs in \(s.key ?? "one you have")"
        default: return "Here\u{2019}s the ticket"
        }
    }

    private func look() {
        guard !Demo.isOn, let m = store.meeting(meetingID), let a = m.actions?.first(where: { $0.id == actionID }) else { return }
        Task { await starter.toJira(a, in: m, store: store) }
    }
}

/// "What can we close?" (0.38): each reason in sight, ticked until the user takes the tick off.
struct CloseOutPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var closer = Closer.shared
    @State private var off: Set<UUID> = []
    @State private var whole: Set<String> = []
    // Gone quiet (0.59).
    @State private var quiet = GoneQuiet()
    @State private var days = GoneQuiet.days
    @State private var leave: Set<GoneQuiet.Ref> = []
    @State private var put: [GoneQuiet.Thing] = []
    private enum Side: Equatable { case meeting(String), kept, aside }
    /// Beside it on iPad and Mac, on a page of its own on iPhone.
    @State private var side: Side?
    /// How many were open before the ones just set aside.
    @State private var before: Int?

    var body: some View {
        ScrollView {
            if wide {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 16) { main }.frame(maxWidth: .infinity, alignment: .leading)
                    if let s = side ?? quiet.groups.first.map({ .meeting($0.id) }) { sideView(s).frame(width: 420) }
                }
                .padding(.horizontal, 28).padding(.vertical, 14).frame(maxWidth: 1240, alignment: .leading).frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 14) { main }.padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .screenBackground().deskPageTitle("What can we close?")
        .navigationDestination(isPresented: Binding(get: { !wide && side != nil }, set: { if !$0 { side = nil } })) {
            ScrollView { if let side { sideView(side).padding(.horizontal, 18).padding(.vertical, 14) } }.screenBackground().inlineTitle().roomForBar()
        }
        // Again after any change made here or taken back.
        .task(id: "\(store.meetings.count)|\(days)|\(UndoCenter.shared.recent.first?.id.uuidString ?? "")|\(store.projects.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0)") { look() }
        .onChange(of: days) { _, d in GoneQuiet.days = d }
        // An hour old or more, it's read again.
        .task { if !Demo.isOn, closer.out == nil || (closer.at.map { Date().timeIntervalSince($0) > 3600 } ?? true) { run() } }
        .onAppear { store.used("close") }
    }

    private func look() {
        let now = store.goneQuiet()
        put = store.thingsAside
        if now != quiet { quiet = now }
        if case .meeting(let id) = side, !now.groups.contains(where: { $0.id == id }) { side = nil }
    }

    @ViewBuilder private func sideView(_ s: Side) -> some View {
        switch s {
        case .meeting(let id): if let g = quiet.groups.first(where: { $0.id == id }) { QuietMeeting(group: g, wide: wide, off: $leave) { setAside($0) } }
        case .kept: QuietKept(things: quiet.kept)
        case .aside: SetAsideList()
        }
    }

    private func setAside(_ n: Int) {
        TubeDrums.play(.done)
        before = before ?? Closer.open(store).items.count + n
        look()
        if !wide { side = nil }
    }

    /// What's gone quiet first, since it's here at once; then what the AI finds.
    @ViewBuilder private var main: some View {
        if let was = before, quiet.count == 0 {
            let now = Closer.open(store).items.count
            BigTitle(now == 1 ? "1 thing is open" : "\(now) things are open", wide: wide)
            Text("It was \(max(was, now)) before.").font(Theme.Pic.plain).foregroundStyle(Theme.ink)
        } else if quiet.count > 0 || !quiet.kept.isEmpty || days != GoneQuiet.usual {
            GoneQuietPart(quiet: quiet, wide: wide, off: $leave, days: $days, beside: wide ? { if case .meeting(let id) = side { return id } else { return side == nil ? quiet.groups.first?.id : nil } }() : nil,
                          open: { side = .meeting($0.id) }, openKept: { side = .kept }, done: setAside)
        }
        let alone = quiet.count == 0 && before == nil
        if closer.working {
            if alone { BigTitle("Going through everything open", wide: wide) } else { PicLabel("GOING THROUGH THE REST") }
            JonasWave(mood: .thinking).frame(height: alone ? 170 : 110)
            if !closer.reading.isEmpty { Text(closer.reading).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            Text(KeepGoing.canLeave ? "You can use another app. It keeps going, and I\u{2019}ll tell you when it\u{2019}s ready." : "You can leave this page. Keep Jonas open until it\u{2019}s done.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        } else if let out = closer.out { found(out.without(aside), alone: alone) } else if let p = closer.problem {
            if alone { BigTitle("That didn\u{2019}t work", wide: wide) }
            Text(p).font(Theme.callout).foregroundStyle(Theme.warning)
            Button("Try again") { run() }.buttonStyle(SmallButtonStyle(primary: true))
        }
        let n = put.count
        if n > 0 {
            Button { side = .aside } label: { PicRow(title: "Set aside, \(n)", detail: "Bring any of them back") { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }.contentShape(Rectangle()) }
                .buttonStyle(.plain).glassCard()
        }
    }

    /// Set aside since the AI looked: not offered again.
    private var aside: Set<CloseOut.Ref> {
        Set(put.map { t in
            switch t.ref {
            case .action(let m, let a): return .action(meeting: m, id: a)
            case .question(let q): return .question(q)
            case .line(let p, let i): return .risk(project: p, id: i)
            }
        })
    }

    private func run() { Task { await closer.run(store) } }

    @ViewBuilder private func found(_ out: CloseOut, alone: Bool) -> some View {
        let n = out.closing, c = out.counts
        let stuck = out.stuck.compactMap { id in store.work.started.first { $0.id == id && $0.state != .dropped } }
        if alone { BigTitle(n == 0 ? "Nothing to close" : n == 1 ? "1 thing can close" : "\(n) things can close", wide: wide) }
        if out.total > 0 { Text("I went through \(NextStep.list([count(c.actions, "action"), count(c.questions, "question"), count(c.risks, "risk")].compactMap { $0 })).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        if wide, alone, quiet.kept.isEmpty {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) { group("LOOKS DONE", out.done, .done); group("OUT OF DATE", out.old, .old) }.frame(maxWidth: .infinity)
                if !out.same.isEmpty || !stuck.isEmpty { VStack(alignment: .leading, spacing: 14) { group("THE SAME THING TWICE", out.same, .same); next(stuck) }.frame(maxWidth: .infinity) }
            }
        } else {
            group("LOOKS DONE", out.done, .done); group("OUT OF DATE", out.old, .old); group("THE SAME THING TWICE", out.same, .same); next(stuck)
        }
        let left = max(0, out.total - n)
        if left > 0 { Text(left == 1 ? "1 other is still worth keeping open." : "\(left) others are still worth keeping open.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        Button { run() } label: { Text("Look again").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    private func count(_ n: Int, _ word: String) -> String? { n == 0 ? nil : "\(n) \(word)\(n == 1 ? "" : "s")" }

    @ViewBuilder private func group(_ title: String, _ rows: [CloseOut.Row], _ part: Closer.Part) -> some View {
        if !rows.isEmpty {
            let shown = whole.contains(title) || rows.count < 5 ? rows : Array(rows.prefix(3)), on = rows.filter { !off.contains($0.id) }
            PicLabel("\(title), \(rows.count)")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, r in
                    let ticked = !off.contains(r.id)
                    Button { if ticked { off.insert(r.id) } else { off.remove(r.id) } } label: {
                        PicRow(title: name(r), detail: r.why, first: i == 0) { PicBox(done: ticked) } end: { EmptyView() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(ticked ? .isSelected : []).accessibilityHint(ticked ? "Leaves it open" : "Closes it with the others")
                }
                // Folded ones are never closed unseen.
                if shown.count < rows.count {
                    Button { withAnimation { _ = whole.insert(title) } } label: { Text("Show \(rows.count - shown.count) more").font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
                let now = on.filter { r in shown.contains { $0.id == r.id } }
                Button(part == .same ? (now.count == 1 ? "Join them" : "Join these \(now.count)") : now.count == 1 ? "Close this one" : "Close these \(now.count)") {
                    withAnimation(.easeOut(duration: 0.25)) { closer.close(part, now, store: store) }
                }
                .buttonStyle(SmallButtonStyle(primary: true)).disabled(now.isEmpty)
            }
            .glassCard()
        }
    }

    private func name(_ r: CloseOut.Row) -> String { if case .risk = r.ref { return "Risk: \(r.text)" } else { return r.text } }

    @ViewBuilder private func next(_ stuck: [Started]) -> some View {
        if !stuck.isEmpty {
            PicLabel("STUCK, \(stuck.count), WITH A NEXT STEP")
            ForEach(stuck) { s in StuckRow(item: s) }
        }
    }
}

/// One that's stuck: folded until it's opened, then the whole draft.
private struct StuckRow: View {
    let item: Started
    @State private var open = false
    var body: some View {
        if open, item.state == .waiting { StartedCard(item: item) } else {
            Button { withAnimation(.easeOut(duration: 0.2)) { open = true } } label: {
                PicRow(title: item.title, detail: item.short) {
                    Image(systemName: item.kind.symbol).font(Theme.callout).foregroundStyle(Theme.link).frame(width: 24)
                } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).glassCard()
        }
    }
}
