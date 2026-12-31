import SwiftUI

// Every meeting (0.55, drawing 48, approved 2026-12-29): the next one, then each day; found by who, what or about when; one menu for a project, a series or what was given to Jonas; and on iPad and Mac
// the meeting itself beside the list. What each part was before is in docs/feature-map.md.

struct AllMeetingsView: View {
    var wide = false
    /// The Meetings place itself: with what's next, and finding in its own bar.
    var place = false
    let push: (DeskRoute) -> Void
    var follow: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var ask = AskAnywhere.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = MeetingFilter.all
    @State private var coming: [UpcomingMeeting] = []
    @State private var rewriting = 0
    @State private var calendarOn = Demo.isOn && Demo.screen == "p-meetings-calendar"
    @State private var month = Date()
    @State private var goTo: Date?
    @State private var picked: UUID?
    /// The whole list, by day: behind "All" (0.63).
    @State private var everything = Demo.isOn && ["p-meetings-calendar", "p-meetings-all"].contains(Demo.screen)
    @State private var briefs: [String: Int] = [:]
    @State private var query = Demo.isOn && Demo.screen == "p-meetings-find" ? "ravi copy test" : ""
    @State private var hits: [Hit]?
    @State private var width: CGFloat = 0
    @FocusState private var typing: Bool

    private struct Hit: Identifiable { var id: UUID; var said: String? }
    private struct Day: Identifiable { var id: Date; var list: [Meeting] }

    /// Room for the list and a meeting side by side.
    private var two: Bool { wide && place && width >= 820 && !typeSize.isAccessibilitySize }
    private var side: CGFloat { wide ? 28 : 18 }
    private var front: Bool { place && !everything && filter == .all }
    private var finding: Bool { place && ask.finding }
    private var clean: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            listSide.frame(maxWidth: two ? 440 : .infinity)
            if two {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea(edges: .bottom)
                besideList.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground()
        .navigationTitle("Meetings").inlineTitle()
        .task {
            guard place else { return }
            let now = Date()
            coming = CalendarReminders.shared.todaysMeetings().filter { ($0.end ?? $0.start.addingTimeInterval(3600)) > now }
            briefs = Dictionary(coming.prefix(4).map { m in let b = store.meetingBrief(m, now: now); return (MeetingBrief.id(m.title, m.start), b.asks.filter { !store.wasAsked($0, b) }.count) }, uniquingKeysWith: { a, _ in a })
        }
        .onAppear { if Demo.isOn, Demo.screen == "p-meetings-find" { ask.finding = true } }
        .onDisappear { stopFinding() }
        .onChange(of: ask.finding) { _, on in if on { typing = true } else { query = ""; hits = nil } }
        .task(id: query) {
            guard !clean.isEmpty else { hits = nil; return }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            let q = MeetingQuery.parse(clean), all = store.activeMeetings
            // Off the main thread: every word of every meeting.
            let found = await Task.detached(priority: .userInitiated) { q.matches(all).map { Hit(id: $0.id, said: q.sentence($0)) } }.value
            if !Task.isCancelled { hits = found }
        }
    }

    // MARK: The list

    private var listSide: some View {
        ScrollViewReader { at in
            VStack(alignment: .leading, spacing: 0) {
                top
                List {
                    Group {
                        if finding { found } else if front { frontList } else {
                            // iPad and Mac keep it above the list, always in sight.
                            if !two, !place, let n = coming.first { next(n) }
                            whichRow
                            days
                        }
                    }
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side))
                }
                .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 10)
                #if os(iOS)
                .listSectionSpacing(0)
                .scrollDismissesKeyboard(.interactively)
                #endif
            }
            .onChange(of: goTo) { _, d in
                guard let d, let m = grouped.first(where: { $0.id == d })?.list.first else { return }
                withAnimation(.easeOut(duration: 0.25)) { at.scrollTo(m.id, anchor: UnitPoint(x: 0.5, y: 0.08)) }
                goTo = nil
            }
        }
        .safeAreaInset(edge: .bottom) { if finding, !wide { box.padding(.horizontal, 16).padding(.vertical, 8).background(Theme.ground) } }
    }

    @ViewBuilder private var top: some View {
        VStack(alignment: .leading, spacing: 10) {
            if place, !front, !finding {
                Button { withAnimation(.easeOut(duration: 0.2)) { everything = false; calendarOn = false; filter = .all } } label: { Label("What needs you", systemImage: "chevron.left").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.bottom, -10)
            }
            HStack(spacing: 10) {
                BigTitle(place ? "Meetings" : filter == .all ? "Meetings" : filter.title(), wide: wide)
                if !finding, place { Button("Find") { ask.finding = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Find a meeting") }
                if !finding, front { Menu { chores } label: { tool("ellipsis") }.menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("More: old meetings, archived, deleted") } else if !finding {
                    Button { withAnimation(.easeOut(duration: 0.2)) { calendarOn.toggle() } } label: { tool("calendar", on: calendarOn) }.buttonStyle(.plain).accessibilityLabel("Calendar").accessibilityHint("Goes to a day").accessibilityValue(calendarOn ? "Open" : "Closed")
                    Menu { chores } label: { tool("ellipsis") }.menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("More: old meetings, archived, deleted")
                }
            }
            if finding, wide { box }
            if calendarOn, !finding, !typeSize.isAccessibilitySize { MonthCard(month: $month, days: counts) { jump($0) } }
            if two, !finding, !front, let n = coming.first { next(n) }
        }
        .padding(.horizontal, side).padding(.top, wide ? 16 : 8).padding(.bottom, 6)
        .sheet(isPresented: Binding(get: { calendarOn && typeSize.isAccessibilitySize }, set: { calendarOn = $0 })) { ScrollView { MonthCard(month: $month, days: counts) { calendarOn = false; jump($0) }.padding(18) }.sheetStyle() }
    }

    private func tool(_ s: String, on: Bool = false) -> some View {
        Image(systemName: s).font(Theme.icon).foregroundStyle(on ? Theme.onButton : Theme.link).frame(width: 44, height: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(on ? Theme.button : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: on ? 0 : 1)).contentShape(Rectangle())
    }

    @ViewBuilder private var chores: some View {
        Button { push(.oldMeetings) } label: { Label("Bring in old meetings", systemImage: "square.and.arrow.down.on.square") }
        let unnamed = store.once("unnamedVoices") { store.activeMeetings.reduce(0) { $0 + UnnamedVoices.open($1).count } }
        if unnamed > 0 { Button { push(.voices) } label: { Label("Voices without a name (\(unnamed))", systemImage: "person.wave.2") } }
        if place { Button(action: follow) { Label("Follow a meeting on another device", systemImage: "ipad.and.iphone") } }
        Button { push(.archived) } label: { Label("Archived", systemImage: "archivebox") }
        Button { push(.deleted) } label: { Label("Recently deleted", systemImage: "trash") }
        let repair = SummaryRepair.candidates(store.keptMeetings)
        if !repair.isEmpty {
            // One AI call for each meeting.
            Button { Task { await rewrite(repair) } } label: { Label(repair.count == 1 ? "Rewrite 1 summary that looks cut off" : "Rewrite \(repair.count) summaries that look cut off", systemImage: "arrow.clockwise") }.disabled(rewriting > 0)
        }
    }

    // MARK: What needs the user first (0.63)

    private struct Waiting: Identifiable { var meeting: Meeting; var count: Int; var first: String; var id: UUID { meeting.id } }

    /// Meetings with changes the user hasn't said yes to, newest first: each project's changes, and their own actions.
    private var waiting: [Waiting] {
        store.once("meetingsWaiting") {
            var n: [UUID: Int] = [:], first: [UUID: String] = [:]
            for s in store.settleSteps(.all) {
                for c in s.changes { n[c.meetingID, default: 0] += 1; if c.action == .status, let l = c.newLevel, let p = s.project { first[c.meetingID] = "\(p) may be \(l.words.lowercased())" } else if first[c.meetingID] == nil { first[c.meetingID] = c.text } }
                for a in s.actions { n[a.meetingID, default: 0] += 1; if first[a.meetingID] == nil { first[a.meetingID] = "Yours: \(Tell.lower(a.item.text))" } }
            }
            return n.compactMap { id, c in store.meeting(id).flatMap { $0.isDeleted || $0.isArchived || $0.isOwn ? nil : Waiting(meeting: $0, count: c, first: first[id] ?? "") } }.sorted { $0.meeting.startedAt > $1.meeting.startedAt }
        }
    }

    @ViewBuilder private var frontList: some View {
        let wait = waiting, ids = Set(wait.prefix(3).map(\.id)), all = store.activeMeetings
        let rest = store.once("meetingsRest") { all.filter { !ids.contains($0.id) }.sorted { $0.startedAt > $1.startedAt }.prefix(4).map { $0 } }
        FrontSection(title: "Coming up", link: "Calendar", go: { withAnimation(.easeOut(duration: 0.2)) { everything = true; calendarOn = true } }) {
            if coming.isEmpty { CalendarAsk(otherwise: "Nothing more on your calendar today.") }
            ForEach(Array(coming.prefix(3).enumerated()), id: \.offset) { _, m in
                let id = MeetingBrief.id(m.title, m.start), n = briefs[id] ?? 0
                FrontRow(title: "\(m.start <= Date() ? "Now" : m.start.clock) \(m.title)", under: n == 0 ? "Nothing to ask" : n == 1 ? "1 thing to ask" : "\(n) things to ask", step: "Get ready", open: { push(.ready(id)) })
            }
            if coming.count > 3 { WordButton("All \(coming.count) today", quiet: true) { push(.prep) } }
        }
        if !wait.isEmpty {
            FrontSection(title: "Waiting for your yes", link: wait.count > 3 ? "All \(wait.count)" : nil, go: { push(.settle) }) {
                ForEach(wait.prefix(3)) { w in
                    FrontRow(title: w.meeting.title, under: w.count == 1 ? w.first : "\(w.count) changes. \(w.first)", step: "Approve", on: two && picked == w.id, open: { open(w.meeting) }, act: { Give.shared.checking = .init(id: w.id) }).contextMenu { menu(w.meeting) }
                }
            }
        }
        FrontSection(title: wait.isEmpty ? "What came out of them" : "What came out of the rest", link: all.isEmpty ? nil : "All \(all.count)", go: { withAnimation(.easeOut(duration: 0.2)) { everything = true } }) {
            if all.isEmpty { Text("Tap Record when your next meeting starts.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8) }
            ForEach(rest) { m in FrontRow(title: m.title, under: "\(TodayTalk.near(m.startedAt, Date()).prefix(1).uppercased() + TodayTalk.near(m.startedAt, Date()).dropFirst()). \(FrontLines.cameOut(m))", on: two && picked == m.id, open: { open(m) }).contextMenu { menu(m) } }
        }
        if rewriting > 0 { Text("Rewriting \(rewriting)\u{2026}").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        Color.clear.frame(height: 24)
    }

    @ViewBuilder private func menu(_ m: Meeting) -> some View {
        if two { Button { push(.meeting(m.id)) } label: { Label("Open as its own page", systemImage: "arrow.up.left.and.arrow.down.right") } }
        Button { store.setArchived(m.id, true) } label: { Label("Archive", systemImage: "archivebox") }
        Button(role: .destructive) { delete(m) } label: { Label("Delete", systemImage: "trash") }
    }

    private func next(_ m: UpcomingMeeting) -> some View {
        VStack(spacing: 0) {
            hair
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    PicLabel(m.start <= Date() ? "NOW" : "NEXT, \(m.start.clock)")
                    Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if coming.count > 1 { Button("All \(coming.count) today") { push(.prep) }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 32).contentShape(Rectangle().inset(by: -6)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Get ready") { push(.ready(MeetingBrief.id(m.title, m.start))) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize().accessibilityLabel("Get ready for \(m.title)")
            }
            .padding(.vertical, 12)
            hair
        }
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    /// All meetings, or one project's, one series' or what was given.
    @ViewBuilder private var whichRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Menu {
                Picker("Which meetings", selection: $filter) {
                    Text("All meetings").tag(MeetingFilter.all)
                    if store.activeMeetings.contains(where: { $0.given != nil }) { Text("Meetings only").tag(MeetingFilter.meetings); Text("Emails and files").tag(MeetingFilter.given) }
                }
                Picker("Projects", selection: $filter) { ForEach(projectNames, id: \.self) { Text($0).tag(MeetingFilter.shelf(.projects, $0)) } }
                Menu("Series") { Picker("Series", selection: $filter) { ForEach(seriesNames, id: \.self) { Text($0).tag(MeetingFilter.shelf(.series, $0)) } } }
            } label: {
                HStack(spacing: 6) { Text(filter.title()).font(Theme.Pic.button); Image(systemName: "chevron.down").font(Theme.caption.weight(.semibold)).accessibilityHidden(true) }
                    .foregroundStyle(Theme.link).frame(minHeight: 48).contentShape(Rectangle())
            }
            .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("Showing \(filter.title())").accessibilityHint("Shows one project's or one series' meetings")
            if case .shelf(let k, let n) = filter {
                Button { push(.shelf(k.rawValue, n)) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open \(n)\u{2019}s page").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            Text(k == .projects ? "Status, still open, decided" : "Still open, decided, last time").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                    }
                    .padding(.bottom, 12).frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if rewriting > 0 { Text("Rewriting \(rewriting)\u{2026}").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.bottom, 8) }
        }
    }

    /// The user's own order first, then the others and what's shared.
    private var projectNames: [String] {
        let have = store.once("meetingProjects") { MeetingLibrary.shelves(store.activeMeetings, kind: .projects).map(\.name) }
        let mine = store.productsInOrder.map(\.name).filter { n in have.contains { MeetingLibrary.key($0) == MeetingLibrary.key(n) } }
        return mine + have.filter { n in !mine.contains { MeetingLibrary.key($0) == MeetingLibrary.key(n) } }
    }
    private var seriesNames: [String] { store.once("meetingSeries") { MeetingLibrary.shelves(store.activeMeetings, kind: .series).map(\.name) } }

    private var shown: [Meeting] {
        store.once("meetingsShown\(filter)") {
            let all = store.activeMeetings.sorted { $0.startedAt > $1.startedAt }
            switch filter {
            case .all: return all
            case .meetings: return all.filter { $0.given == nil }
            case .given: return all.filter { $0.given != nil }
            case .shelf(let k, let n):
                let ids = Set(MeetingLibrary.shelves(all, kind: k).first { MeetingLibrary.key($0.name) == MeetingLibrary.key(n) }?.meetingIDs ?? [])
                return all.filter { ids.contains($0.id) }
            }
        }
    }

    private var grouped: [Day] { store.once("meetingDays\(filter)") { Self.group(shown) } }
    private var counts: [Date: Int] { Dictionary(grouped.map { ($0.id, $0.list.count) }, uniquingKeysWith: +) }

    private static func group(_ list: [Meeting]) -> [Day] {
        var out: [Day] = []
        for m in list {
            let d = Calendar.current.startOfDay(for: m.startedAt)
            if out.last?.id == d { out[out.count - 1].list.append(m) } else { out.append(Day(id: d, list: [m])) }
        }
        return out
    }

    @ViewBuilder private var days: some View {
        let list = grouped
        if list.isEmpty { Text(filter == .all ? "Tap Record when your next meeting starts." : "None yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 10) }
        ForEach(list) { d in section(d.id, d.list, said: [:]) }
    }

    private func section(_ day: Date, _ list: [Meeting], said: [UUID: String]) -> some View {
        Section {
            ForEach(list) { m in row(m, said: said[m.id]).id(m.id) }
        } header: {
            PicLabel(Self.title(day)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 6).background(Theme.ground)
                .accessibilityAddTraits(.isHeader)
                .listRowInsets(EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side))
        }
    }

    static func title(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "TODAY" }
        if Calendar.current.isDateInYesterday(d) { return "YESTERDAY" }
        let year = Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year)
        return (year ? d.formatted(.dateTime.weekday(.wide).month(.wide).day()) : d.formatted(.dateTime.weekday(.wide).month(.wide).day().year())).uppercased()
    }

    private func row(_ m: Meeting, said: String?) -> some View {
        let on = two && picked == m.id
        return VStack(alignment: .leading, spacing: 0) {
            hair
            Button { open(m, said: said) } label: {
                MeetingDayRow(meeting: m, said: said, words: finding ? MeetingQuery.parse(clean).words : [], project: { if case .shelf(.projects, _) = filter { return false } else { return true } }())
                    .padding(.vertical, 10).padding(.horizontal, on ? 10 : 0)
                    .background { if on { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }
                    .padding(.horizontal, on ? -10 : 0).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { delete(m) } label: { Label("Delete", systemImage: "trash") }
            Button { store.setArchived(m.id, true) } label: { Label("Archive", systemImage: "archivebox") }.tint(Theme.inkFaint)
        }
        .contextMenu { menu(m) }
    }

    private func open(_ m: Meeting, said: String? = nil) {
        if let said { LookedFor.words[m.id] = said }
        typing = false
        if two { picked = m.id } else { push(.meeting(m.id)) }
    }

    private func jump(_ day: Date) {
        guard let d = MonthGrid.nearest(day, in: grouped.map(\.id)) else { return }
        goTo = d
        Platform.announce(Self.title(d).capitalized)
    }

    // MARK: Beside the list

    @ViewBuilder private var besideList: some View {
        if let id = picked ?? (front ? waiting.first?.id ?? grouped.first?.list.first?.id : coming.isEmpty ? grouped.first?.list.first?.id : nil), store.meeting(id).map({ !$0.isDeleted }) ?? false {
            MeetingDetailView(meetingID: id, beside: true) { push(.meeting(id)) }.id(id)
        } else if !coming.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    PicLabel("COMING TODAY")
                    ForEach(Array(coming.enumerated()), id: \.offset) { n, m in
                        PicRow(title: m.title, detail: m.start <= Date() ? "Now" : m.start.clock, first: n == 0) { EmptyView() } end: {
                            Button("Get ready") { push(.ready(MeetingBrief.id(m.title, m.start))) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Get ready for \(m.title)")
                        }
                    }
                }
                .glassCard().padding(24)
            }
        } else { Color.clear }
    }

    // MARK: Finding

    private func stopFinding() { typing = false; ask.finding = false }

    private var box: some View {
        HStack(spacing: 6) {
            HStack(spacing: 10) {
                Pic(.find, 20, color: Theme.link)
                TextField("Who, what, or about when", text: $query).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).submitLabel(.search)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel("Clear") }
            }
            .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 0).frame(minHeight: 52)
            .background(Capsule().fill(Theme.surface)).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
            Button("Cancel") { stopFinding() }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minWidth: 60, minHeight: 44).contentShape(Rectangle()).keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private var found: some View {
        if clean.isEmpty {
            Text("Type what you remember: a name, a word, or about when. \u{201C}Early December\u{201D} and \u{201C}last week\u{201D} work too.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(.vertical, 10)
        } else {
            let q = clean
            more("Ask Jonas: \u{201C}\(q)\u{201D}", "sparkles") { stopFinding(); push(.newDiscussion(q, "all")) }
            if let hits {
                Text(hits.isEmpty ? "No meeting has all of that. Try fewer words." : hits.count == 1 ? "1 meeting" : "\(hits.count) meetings").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8)
                let said = Dictionary(hits.compactMap { h in h.said.map { (h.id, $0) } }, uniquingKeysWith: { a, _ in a })
                ForEach(Self.group(hits.compactMap { store.meeting($0.id) })) { d in section(d.id, d.list, said: said) }
                more("Look everywhere: projects, people, actions and Jira", "magnifyingglass") { FindPlace.first = q; stopFinding(); push(.find) }.padding(.top, 10)
            }
        }
    }

    private func more(_ t: String, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 24).accessibilityHidden(true)
                Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .padding(.vertical, 8).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Changes

    private func delete(_ m: Meeting) {
        if picked == m.id { picked = nil }
        store.softDelete(m.id)
        UndoCenter.shared.record("Deleted \(m.title)") { [store] in store.restore(m.id) }
    }

    private func rewrite(_ ids: [UUID]) async {
        rewriting = ids.count
        for id in ids {
            if await Summarizer.summarize(meetingID: id, store: store) == nil { SummaryRepair.markDone(id) }
            rewriting -= 1
        }
        rewriting = 0
        store.removeOrphanPages()
    }
}

/// A meeting under its day: its name, when, what about, who and what's the user's, then one line that says something.
struct MeetingDayRow: View {
    let meeting: Meeting
    @EnvironmentObject private var store: MeetingStore
    /// The sentence that was found, and the words looked for.
    var said: String? = nil
    var words: [String] = []
    var project = true

    var body: some View {
        let line = said.map { "\u{201C}\($0)\u{201D}" } ?? MeetingLine.line(meeting.summary), yours = MeetingLine.yours(meeting)
        let about = project ? MeetingLibrary.projects(of: meeting).prefix(2).joined(separator: " and ") : ""
        let rest = [meeting.startedAt.clock + (meeting.endedAt == nil ? ", not ended" : ""), about, MeetingLine.people(meeting, me: AppSettings.userName)].filter { !$0.isEmpty }.joined(separator: ", ")
        VStack(alignment: .leading, spacing: 2) {
            Text(marked(store.toYou(meeting.title))).font(Theme.Pic.text).foregroundStyle(Theme.ink).lineLimit(2)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let g = meeting.given { Image(systemName: g.kind.symbol).font(Theme.caption).foregroundStyle(Theme.link).accessibilityLabel(g.kind.word) }
                (Text(marked(rest)).foregroundColor(Theme.inkSecondary) + (yours == 0 ? Text("") : Text(", ").foregroundColor(Theme.inkSecondary) + Text("\(yours) yours").font(Theme.Pic.subStrong).foregroundColor(Theme.link))).font(Theme.Pic.sub)
            }
            if !line.isEmpty { Text(marked(line)).font(Theme.Pic.sub).foregroundStyle(Theme.ink).lineLimit(said == nil ? 1 : 3) }
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The words looked for stand out.
    private func marked(_ s: String) -> AttributedString {
        var out = AttributedString(s)
        for w in words {
            var from = out.startIndex
            while from < out.endIndex, let r = out[from...].range(of: w, options: [.caseInsensitive]) {
                out[r].backgroundColor = Theme.selected
                out[r].underlineStyle = .single
                from = r.upperBound
            }
        }
        return out
    }
}

/// A month with a dot on each day that had a meeting. Tap a day and the list goes there.
struct MonthCard: View {
    @Binding var month: Date
    let days: [Date: Int]
    let go: (Date) -> Void
    @State private var on: Date?
    private var cal: Calendar { .current }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Text(month.formatted(.dateTime.month(.wide).year())).font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                step(-1, "chevron.left", "Earlier month")
                step(1, "chevron.right", "Later month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(Array(names.enumerated()), id: \.offset) { _, n in Text(n).font(Theme.Pic.label).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                ForEach(Array(MonthGrid.days(month).enumerated()), id: \.offset) { _, d in if let d { cell(d) } else { Color.clear.frame(height: 44) } }
            }
        }
        .glassCard()
    }

    private var names: [String] { let s = cal.veryShortWeekdaySymbols, f = cal.firstWeekday - 1; return Array(s[f...] + s[..<f]) }

    private func step(_ n: Int, _ symbol: String, _ label: String) -> some View {
        Button { month = cal.date(byAdding: .month, value: n, to: month) ?? month } label: { Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label).disabled(n > 0 && cal.isDate(month, equalTo: Date(), toGranularity: .month))
    }

    private func cell(_ d: Date) -> some View {
        let n = days[d] ?? 0, picked = on.map { cal.isDate($0, inSameDayAs: d) } ?? false
        return Button { on = d; go(d) } label: {
            VStack(spacing: 2) {
                Text(d.formatted(.dateTime.day())).font(n > 0 ? Theme.Pic.text : Theme.Pic.plain).foregroundStyle(picked ? Theme.onButton : n > 0 ? Theme.ink : Theme.inkSecondary)
                Circle().fill(picked ? Theme.onButton : Theme.link).frame(width: 6, height: 6).opacity(n > 0 ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44).background { if picked { Capsule().fill(Theme.button).padding(.horizontal, 2) } }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(d > Date())
        .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(n == 0 ? "no meetings" : n == 1 ? "1 meeting" : "\(n) meetings")").accessibilityAddTraits(picked ? .isSelected : [])
    }
}
