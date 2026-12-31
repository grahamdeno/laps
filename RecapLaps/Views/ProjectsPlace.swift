import SwiftUI

// Projects (0.56, drawings 52 and 53 A, approved 2026-12-29). Its one job: see where work is stuck across every project, and leave knowing the one thing to push and who can move it.
// One loud thing, then clashes, then every project in one honest line. What the page before it held moved: docs/feature-map.md says where.

/// How a project stands, by shape and colour, the same everywhere. "Not enough known" is never a tick.
struct StandMark: View {
    let mark: ProjectStand.Mark
    var size: CGFloat = 20
    var body: some View {
        switch mark {
        case .warn: Pic(.warn, size, color: Theme.warning)
        case .fine: Pic(.check, size, color: Theme.live)
        case .unknown: Image(systemName: "questionmark.circle.dashed").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

/// What's stuck, and what really waits on it, with real dates.
struct StuckChain: View {
    let stuck: Stuck
    @ScaledMetric(relativeTo: .headline) private var side: CGFloat = 26

    var body: some View {
        let now = Date(), held = Array(stuck.held.prefix(4))
        VStack(alignment: .leading, spacing: 0) {
            row(stuck.title, under(now), first: true, last: held.isEmpty && stuck.held.count <= 4)
            ForEach(Array(held.enumerated()), id: \.offset) { n, h in
                row(h.title, h.date.map { "\($0 < now ? "Was due" : "Due") \(Push.near($0, now))" } ?? "No date yet", first: false, last: n == held.count - 1)
            }
            if stuck.held.count > held.count { Text("and \(stuck.held.count - held.count) more").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.leading, side + 14) }
        }
        .accessibilityElement(children: .combine)
    }

    private func under(_ now: Date) -> String {
        let who = stuck.yours ? "With you" : stuck.holder.map { "With \(MeetingBrief.first($0))" } ?? "No owner heard yet"
        return who + (stuck.due.map { ", \($0 < now ? "was due" : "due") \(Push.near($0, now))" } ?? "")
    }

    private func row(_ title: String, _ detail: String, first: Bool, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                if first { Circle().fill(Theme.warning.opacity(0.18)).frame(width: side + 10, height: side + 10) }
                Diamond().fill(first ? Theme.warning : Theme.surface).overlay(Diamond().stroke(first ? Theme.warning : Theme.line, style: StrokeStyle(lineWidth: 3, lineJoin: .round))).frame(width: first ? side * 0.8 : side * 0.66, height: first ? side * 0.8 : side * 0.66)
            }
            .frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text(detail).font(Theme.Pic.sub).foregroundStyle(first ? Theme.warning : Theme.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.bottom, last ? 0 : 18)
        .background(alignment: .topLeading) {
            if !last { Dashes().stroke(Theme.inkFaint, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 8])).frame(width: 3).padding(.leading, side / 2 - 1.5).padding(.top, side / 2) }
        }
    }

    private struct Diamond: Shape {
        func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY)); p.closeSubpath(); return p }
    }
    private struct Dashes: Shape {
        func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); return p }
    }
}

/// How Jonas knows, and what it beat.
struct PushProof: View {
    let pushing: MeetingStore.Pushing
    let push: (DeskRoute) -> Void

    var body: some View {
        if let s = pushing.top {
            if !s.held.isEmpty || s.due != nil { StuckChain(stuck: s) }
            if !s.said.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    PicLabel("HOW I KNOW")
                    Text("\u{201C}\(s.said)\u{201D}").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if let id = s.meeting {
                        Button { push(.meeting(id)) } label: { Text(s.from).font(Theme.Pic.sub).foregroundStyle(Theme.link).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 11).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.vertical, -9).accessibilityHint("Opens the meeting")
                    } else { Text(s.from).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
            }
        }
    }
}

struct PushBeat: View {
    let pushing: MeetingStore.Pushing
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PicLabel("WHAT IT BEAT").padding(.bottom, 6)
            if pushing.beat.isEmpty { Text("Nothing else is recorded as stuck.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            ForEach(pushing.beat.prefix(5)) { s in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                Button { push(.project(s.project)) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Push.headline(s)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(Push.why(s, now: Date())).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.vertical, 10).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens \(s.project)")
            }
            if let m = pushing.matter {
                FlowButtons {
                    Button("It\u{2019}s not stuck") { store.drop(m) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Jonas won\u{2019}t bring it up again unless a meeting does")
                    Button("Pick another") { store.putOff(m) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("This one comes back tomorrow")
                    Button("Everything about it") { push(.matter(m.id)) }.buttonStyle(SmallButtonStyle(primary: false))
                }
                .padding(.top, 12)
            }
        }
    }
}

/// The one loud thing on the page: the project to push, opened in the list (0.74). What it says is what Today says.
struct PushBlock: View {
    let matter: Matter
    var stuck: Stuck? = nil
    var next = false
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let page = store.project(named: matter.project)
        VStack(alignment: .leading, spacing: 10) {
            Text(next ? "PUSH THIS NEXT" : "PUSH THIS").font(Theme.Pic.label).tracking(0.3).foregroundStyle(Theme.link)
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Button { push(.project(matter.project)) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 11) {
                            PlaceNumber(place: store.place(of: matter.project))
                            Text(matter.project).font(wide ? Theme.Pic.bigWide : Theme.Pic.big).tracking(-0.47).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityHint("Opens \(matter.project)")
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: "triangle.fill").font(Theme.caption).accessibilityHidden(true)
                        Text(state(page)).font(Theme.Pic.text).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.warning)
                    Text(store.named(matter.line)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    FlowButtons {
                        ForEach(Array(store.moves(matter, now: Date()).prefix(2).enumerated()), id: \.offset) { n, x in
                            Button(x.words) { act(x) }.buttonStyle(SmallButtonStyle(primary: n == 0))
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(n == 0 ? Color.clear : Theme.surface))
                        }
                    }
                    .padding(.top, 4)
                    if !wide || stuck?.said.isEmpty != false { why }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if wide, let s = stuck, !s.said.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        PicLabel("HOW I KNOW")
                        Text("\u{201C}\(s.said)\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Text(s.from).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        why
                    }
                    .padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(Theme.name).frame(width: 3) }
                    .frame(width: 270, alignment: .leading)
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.push))
        .accessibilityElement(children: .contain)
    }

    /// Its marked status and what's so, when they differ.
    private func state(_ page: ProjectStatus?) -> String {
        let it = Push.bare(stuck.map { $0.kind == "ask" ? "Needs \(Tell.lower($0.title))" : "Stuck on \(Tell.lower(Push.bare($0.title, $0.project)))" } ?? matter.title, matter.project)
        return page?.level == .onTrack && stuck != nil ? "Marked on track, but \(Tell.lower(it))" : it
    }

    /// The chain, the words it rests on, what it beat, and "It's not stuck".
    private var why: some View {
        Button { push(.whyPush) } label: { Text("Why this one \u{203A}").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    /// The same things Today does with it.
    private func act(_ x: NextMove) {
        switch x {
        case .askAt(_, let t, let start, let q): store.askMatter(matter, q, title: t, start: start)
        case .write(let s): store.writeTo(s, about: matter)
        case .choose(let c, _), .jira(let c): store.settle(matter, c); TubeDrums.play(.right)
        case .done: store.finishAction(matter); TubeDrums.play(.done)
        case .finish: store.finish(matter); TubeDrums.play(.done)
        case .ask(let who, let q, let p): UndoCenter.shared.telling = .question(q, who: who, project: p.isEmpty ? nil : p)
        case .nudge: store.nudge(x, about: matter)
        case .read, .answer, .help: push(.matter(matter.id))
        }
    }
}

struct ProjectsPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var typed = ""
    @State private var naming = false
    @State private var ordering = Demo.isOn && Demo.screen == "p-ordering"

    /// With the conversation open beside it there's less room (0.74): the words go under each other, as on iPhone, never a letter to a line.
    @State private var width: CGFloat = 1000
    private var roomy: Bool { wide && width >= 700 }

    var body: some View {
        if ordering { SetOrderPage(wide: wide, open: { push(.project($0)) }, push: push) { ordering = false } } else { page }
    }

    private var page: some View {
        let pages = store.productsInOrder, p = store.pushing(), need = store.needed()
        return ScrollView {
            Group {
                // One list in the user's order, with the one to push opened over it (0.74, drawing 83).
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            BigTitle("Projects", wide: wide)
                            if !pages.isEmpty { small(need.isEmpty ? "None needs you now" : need.count == 1 ? "1 needs you" : "\(need.count) need you") }
                        }
                        Spacer(minLength: 6)
                        tools(pages)
                    }
                    main(p); list(pages.filter { $0.name != p.matter?.project || p.matter == nil }, need: need); asked(pages)
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground()
        .alert("New project", isPresented: $adding) {
            TextField("Name", text: $typed)
            Button("Add") { store.addProject(typed) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $naming) {
            NavigationStack {
                ScrollView { VStack(alignment: .leading, spacing: 14) { NewProjectNames(most: 30); if store.newProjectNames.isEmpty { Text("No names left to check.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) } }.padding(18) }
                    .screenBackground().navigationTitle("Names from meetings").inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { naming = false } } }
            }
            .environmentObject(store).sheetStyle()
        }
    }

    /// Reports, and what's rarely needed.
    private func tools(_ pages: [ProjectStatus]) -> some View {
        HStack(spacing: 8) {
            if roomy, pages.count > 1 { Button("Change the order") { ordering = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize() }
            if !pages.isEmpty { Button("Reports") { push(.tellAll) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize() }
            Menu {
                Button("New project", systemImage: "plus") { typed = ""; adding = true }
                if pages.count > 1 { Button("Change the order", systemImage: "arrow.up.arrow.down") { ordering = true } }
                if !store.newProjectNames.isEmpty { Button("Names from meetings, \(store.newProjectNames.count)", systemImage: "questionmark.folder") { naming = true } }
                if store.hasSharedMeetings { Button("Across projects", systemImage: "arrow.triangle.branch") { push(.across) } }
            } label: {
                Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 48, height: 44).overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Rectangle())
            }
            .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("More: new project, order, across projects")
        }
    }

    @ViewBuilder private func main(_ p: MeetingStore.Pushing) -> some View {
        if let w = p.waiting.first {
            VStack(alignment: .leading, spacing: 4) {
                Text("WITH \(MeetingBrief.first(w.who).uppercased()) NOW").font(Theme.Pic.label).tracking(0.3).foregroundStyle(Theme.link)
                Text("You wrote about \(Tell.the(w.stuck.title)) for \(w.stuck.project)").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                small("I\u{2019}ll bring it back \(TodayTalk.near(BackPlan.workday(w.since, 2, .current), Date())) if nobody says it\u{2019}s done." + (p.waiting.count > 1 ? " \(p.waiting.count - 1) more like it." : ""))
                Button("It\u{2019}s done") { cleared(w.stuck) }.buttonStyle(SmallButtonStyle(primary: false)).padding(.top, 6).accessibilityHint("\(w.stuck.title) is finished")
            }
        }
        if let m = p.matter {
            PushBlock(matter: m, stuck: p.top, next: !p.waiting.isEmpty, wide: roomy, push: push)
        } else if let q = store.maybeStuck() { maybe(q) }
        else if !store.productsInOrder.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing is recorded as stuck").font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                small("I only know what meetings and Jira say waits on what. If something\u{2019}s stuck, tell me and I\u{2019}ll keep it here.")
            }
        } else {
            NewProjectNames(most: 5)
            Text("Name a project, or record a meeting and Jonas asks about the names it hears.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
            Button("New project") { typed = ""; adding = true }.buttonStyle(SmallButtonStyle(primary: true))
        }
    }

    /// Not sure: a plain question, never the loud block.
    private func maybe(_ q: MaybeStuck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PicLabel("I CAN\u{2019}T TELL YET")
            Text("Does \(Tell.the(q.waits)) wait on \(Tell.the(q.title))?").font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            small("\(q.project). Your answer is how I learn what\u{2019}s stuck. Nothing else is recorded as stuck.")
            FlowButtons {
                Button("Yes, it waits") { store.answerWaits([(q.from, q.to)], true, in: q.project) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("No") { store.answerWaits([(q.from, q.to)], false, in: q.project) }.buttonStyle(SmallButtonStyle(primary: false))
                if let w = q.who { Button("Ask \(MeetingBrief.first(w))") { UndoCenter.shared.telling = .question("Does \(Tell.the(q.waits)) wait on \(Tell.the(q.title))?", who: w, project: q.project) }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
            .padding(.top, 5)
        }
    }

    private func cleared(_ s: Stuck) {
        if s.kind == "date" { store.finishMilestone(s.itemID, true, in: s.project) } else { store.closeAsk(s.itemID, in: s.project) }
        TubeDrums.play(.done)
    }

    @ViewBuilder private func list(_ pages: [ProjectStatus], need: [String: Needed]) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(pages) { p in
                    let s = store.stand(p), place = store.place(of: p.name), n = need[p.name], line = n.map { "Needs you: " + store.toYou(Tell.lower($0.what)) } ?? s.text, warn = n != nil || s.mark == .warn
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Button { push(.project(p.name)) } label: {
                        HStack(alignment: .top, spacing: 11) {
                            PlaceNumber(place: place)
                            StandMark(mark: warn ? .warn : s.mark, size: 21)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                Text(line).font(Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 12).frame(minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                    .accessibilityLabel("\(place.map { "Number \($0), " } ?? "")\(p.name). \(n == nil ? s.mark.words + ". " : "")\(line)")
                }
                if !roomy, pages.count > 1 { word("Change the order \u{203A}") { ordering = true }.padding(.top, 4) }
            }
        }
    }

    /// Questions about the order, only when there's one.
    @ViewBuilder private func asked(_ pages: [ProjectStatus]) -> some View {
        if let h = store.orderHeard { OrderHeardCard(heard: h) }
        if let g = store.portfolioGap { PortfolioGapCard(gap: g, open: { push(.project(g.project)) }) }
    }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
    private func word(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Why this one, on iPhone: the chain, the words, and what it beat.
struct WhyPushPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let p = store.pushing()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                BigTitle(p.top == nil ? "Nothing is recorded as stuck" : "Why push this", wide: wide)
                if let m = p.matter { Text(m.title).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, -12) }
                PushProof(pushing: p, push: push)
                if p.top != nil { PushBeat(pushing: p, push: push) }
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
    }
}

/// Reports: one true line for each project, ready to say or copy, and every written report one tap away (0.56).
struct TellAllPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var copied = false

    var body: some View {
        let pages = store.productsInOrder
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BigTitle("If someone asks", wide: wide)
                Text("One true line each, in your order.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(.top, 4).padding(.bottom, 14)
                ForEach(pages) { p in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Button { push(.project(p.name)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            Text(store.sayLine(p)).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens \(p.name)")
                }
                FlowButtons {
                    Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = pages.map { "\($0.name): \(store.sayLine($0))" }.joined(separator: "\n"); copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Weekly") { push(.update(DailyUpdate.Kind.weekly.rawValue)) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("For leaders") { push(.update(DailyUpdate.Kind.leadership.rawValue)) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("More reports") { push(.update("")) }.buttonStyle(SmallButtonStyle(primary: false))
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, 14).frame(maxWidth: 820, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
    }
}
