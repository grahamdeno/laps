import SwiftUI

// A product by functional area (0.13, approved 2026-12-25): who works on it, in what order, and what waits on what; a team
// that was listed as a project put where it belongs; and who is on what across every product.

extension MeetingStore {
    /// A product's work by area, for its page.
    func work(for name: String) -> ProductWork { once("work|" + name) { workOut(name) } }
    private func workOut(_ name: String) -> ProductWork {
        let page = project(named: name)
        let acts: [ProductWork.Act] = keptMeetings.flatMap { m in
            (m.actions ?? []).filter { a in
                guard !a.done, !a.isDismissed, !a.isMaybe else { return false }
                return a.projects(in: m).contains { page?.matches($0) ?? (MeetingLibrary.key($0) == MeetingLibrary.key(name)) }
            }.map { ProductWork.Act(meeting: m, item: $0) }
        }
        let me = AppSettings.userName.trimmingCharacters(in: .whitespaces)
        return ProductWork.build(project: page?.name ?? name, page: page, actions: acts, jira: jiraItems(forPage: name), knowHow: knowHow,
                                 people: people, me: me.isEmpty ? "You" : me)
    }

    /// Products by name, without pages that are one of the user's own areas.
    var products: [ProjectStatus] {
        once("products") { projects.filter { !knowHow.isTeam($0) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    }
    var teamPages: [ProjectStatus] { projects.filter { knowHow.isTeam($0) }.sorted { $0.name < $1.name } }
}

/// Someone's initials. A dashed ring: they're helping from another team.
struct Face: View {
    let worker: ProductWork.Worker
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 30

    var body: some View {
        let letters = GoesBy.shown(worker.name).split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        Text(letters).font(Theme.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(worker.helping ? Theme.ink : Theme.onAccent)
            .frame(width: size, height: size)
            .background(Circle().fill(worker.helping ? Color.clear : Theme.accent))
            .photo(of: worker.name, side: size)
            .overlay(Circle().strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: worker.helping ? [4, 3] : [])))
            .accessibilityHidden(true)
    }
}

struct Faces: View {
    let people: [ProductWork.Worker]
    var most = 3
    var body: some View {
        HStack(spacing: 4) {
            ForEach(people.prefix(most)) { Face(worker: $0) }
            if people.count > most { Text("+\(people.count - most)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        .fixedSize()
    }

    static func words(_ people: [ProductWork.Worker]) -> String {
        people.map { $0.helping ? "\(GoesBy.shown($0.name)), helping" : GoesBy.shown($0.name) }.joined(separator: "; ")
    }
}

private func shortDay(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

// MARK: On a product's page

/// Who works on a product, by functional area. On iPad and Mac each area is a track, in time order; elsewhere it's a list.
struct ProductAreas: View {
    let name: String
    var wide = false
    /// The page is one to act on (0.26): the tracks become the roadmap.
    var act = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var step: WorkStep?

    var body: some View {
        let w = store.work(for: name)
        let placed = w.areas.filter { !$0.id.isEmpty }
        let roadmap = act && wide && !typeSize.isAccessibilitySize && !w.steps.isEmpty
        if roadmap { RoadmapCard(work: w, project: name, openStep: { step = $0 }, openArea: { push(.productArea(w.project, $0)) }) }
        if !placed.isEmpty {
            if !roadmap { DeskCard(title: "BY TEAM") {
                if let line = w.headline { Text(line).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink) }
                if wide, !typeSize.isAccessibilitySize, !w.steps.isEmpty {
                    TracksView(work: w, openStep: { step = $0 }, openArea: { push(.productArea(w.project, $0)) })
                    TrackKey()
                } else {
                    ForEach(Array(w.areas.enumerated()), id: \.element.id) { i, a in
                        if i > 0 { Divider().overlay(Theme.hairline) }
                        row(a, w)
                    }
                    if w.areas.contains(where: { $0.people.contains(where: \.helping) }) {
                        Text("A dashed ring means they're helping from another team.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                }
            } }
            WaitsToCheck(work: w)
            ForEach(w.clashes(), id: \.step.id) { c in
                DeskCard(title: "DATES THAT DON'T FIT") {
                    Text("\(c.step.title) is due \(c.step.date.map(shortDay) ?? ""), before what it waits on.").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("\(c.needs.title) is due \(c.needs.date.map(shortDay) ?? "").").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    Button("Look at it") { step = c.step }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        } else if store.knowHow.areas.isEmpty, !w.steps.isEmpty || w.areas.contains(where: { $0.open > 0 }) {
            Button { push(.people) } label: {
                PlaceRow(title: "Split this by team", detail: "Name your teams once, or take them from Jira's components", symbol: "person.3")
            }
            .buttonStyle(.plain)
        }
        // Kept outside the branches so the sheet stays up while the card changes under it.
        Color.clear.frame(height: 0).accessibilityHidden(true)
            .detail(item: $step) { s in StepSheet(stepID: s.id, project: name, push: push).environmentObject(store) }
    }

    private func row(_ a: ProductWork.Area, _ w: ProductWork) -> some View {
        let l = w.line(a)
        return Button { push(.productArea(w.project, a.id)) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if l.warn { Image(systemName: "exclamationmark.triangle.fill").font(Theme.caption2).foregroundStyle(Theme.warning).accessibilityHidden(true) }
                        Text(l.text).font(Theme.caption).foregroundStyle(l.warn ? Theme.warning : Theme.inkSecondary).lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Faces(people: a.people)
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(a.name). \(l.text). \(Faces.words(a.people))")
    }
}

/// What Jira or a meeting says waits on something else, for the user to confirm.
struct WaitsToCheck: View {
    let work: ProductWork
    @EnvironmentObject private var store: MeetingStore
    @State private var all = false

    var body: some View {
        let list = work.toCheck
        if !list.isEmpty, store.project(named: work.project) != nil {
            let shown = all ? list : Array(list.prefix(3))
            DeskCard(title: "DOES THIS WAIT ON THAT? · \(list.count)") {
                ForEach(shown) { w in
                    if let a = work.step(w.from), let b = work.step(w.to) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(b.title) waits on \(a.title)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(why(w, a)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            FlowButtons {
                                Button("Yes") { store.answerWaits([(w.from, w.to)], true, in: work.project) }.buttonStyle(SmallButtonStyle(primary: true))
                                Button("No") { store.answerWaits([(w.from, w.to)], false, in: work.project) }.buttonStyle(SmallButtonStyle(primary: false))
                            }
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
                if list.count > 3 {
                    HStack {
                        Button(all ? "Show fewer" : "Show all \(list.count)") { withAnimation { all.toggle() } }
                        Spacer()
                        // Only the ones in sight.
                        Button("Yes to these \(shown.count)") { store.answerWaits(shown.map { ($0.from, $0.to) }, true, in: work.project) }
                    }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                }
            }
        }
    }

    private func why(_ w: Wait, _ first: WorkStep) -> String {
        var out = w.source == .jira ? "From a link in Jira." : w.heard.map { "Heard: \u{201C}\($0)\u{201D}" } ?? "Heard in a meeting."
        if w.agreed == false { out += " \(first.area ?? "Whoever does it") hasn't agreed to it yet." }
        return out
    }
}

// MARK: Tracks

struct TrackKey: View {
    var body: some View {
        FlowButtons {
            mark("checkmark", "Done", Theme.inkSecondary)
            mark("exclamationmark.triangle.fill", "Late", Theme.warning)
            mark("arrow.right", "Waits on it", Theme.ink)
            mark("arrow.right.circle.dotted", "To check", Theme.inkSecondary)
        }
        .accessibilityHidden(true)
    }
    private func mark(_ symbol: String, _ words: String, _ c: Color) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).foregroundStyle(c); Text(words).foregroundStyle(Theme.inkSecondary) }.font(Theme.caption)
    }
}

/// One track for each area, steps left to right in time order, and a line from each step to what waits on it.
struct TracksView: View {
    let work: ProductWork
    let openStep: (WorkStep) -> Void
    let openArea: (String) -> Void
    /// A milestone dropped somewhere else on the tracks: its id, the column, and the layout it was dropped on (0.26).
    var drop: ((String, Int, TrackLayout) -> Void)? = nil
    @ScaledMetric(relativeTo: .caption) private var cardWidth: CGFloat = 126
    @ScaledMetric(relativeTo: .caption) private var cardHeight: CGFloat = 54
    private let gap: CGFloat = 40
    private let top: CGFloat = 30

    private var pitch: CGFloat { cardWidth + gap }
    private var rowHeight: CGFloat { cardHeight + 26 }

    var body: some View {
        let rows = work.areas
        let steps = work.steps
        let t = TrackLayout.make(steps, waits: work.waits)
        let row = Dictionary(rows.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let width = CGFloat(max(t.count, 1)) * pitch + 24
        let height = top + CGFloat(rows.count) * rowHeight
        let nowX = CGFloat(t.now) * pitch + 4
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: top)
                ForEach(rows) { a in heading(a).frame(height: rowHeight, alignment: .leading) }
            }
            .frame(width: 172, alignment: .leading)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        Theme.surfaceRaised.opacity(0.45).frame(width: max(nowX, 0), height: height).accessibilityHidden(true)
                        lines(rows: rows.count, width: width)
                        ForEach(work.waits) { w in arrow(w, t, row) }
                        now(nowX, height)
                        ForEach(rows) { a in
                            ForEach(a.steps) { s in
                                movable(s).offset(x: x(s, t), y: y(s, row) - cardHeight / 2)
                            }
                        }
                    }
                    .frame(width: width, height: height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { ids, at in
                        guard let drop, let id = ids.first else { return false }
                        drop(id, max(0, Int(at.x / pitch)), t)
                        return true
                    }
                }
                .onAppear { proxy.scrollTo("now", anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tracks, one for each team")
    }

    private func x(_ s: WorkStep, _ t: TrackLayout) -> CGFloat { CGFloat(t.column[s.id] ?? 0) * pitch + gap / 2 + 4 }
    private func y(_ s: WorkStep, _ row: [String: Int]) -> CGFloat { top + (CGFloat(row[s.areaID] ?? 0) + 0.5) * rowHeight }

    private func heading(_ a: ProductWork.Area) -> some View {
        Button { openArea(a.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(a.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.85)
                if a.people.isEmpty {
                    Text("Nobody yet").font(Theme.caption).foregroundStyle(a.open > 0 ? Theme.warning : Theme.inkSecondary)
                } else { Text(names(a.people)).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(a.name). \(a.people.isEmpty ? "Nobody yet" : Faces.words(a.people)). \(work.line(a).text)")
        .accessibilityHint("Opens the team on this project")
    }

    /// "Luis, + Sam": a plus is someone helping from another team.
    private func names(_ p: [ProductWork.Worker]) -> String {
        p.prefix(3).map { ($0.helping ? "+ " : "") + ($0.name.split(separator: " ").first.map(String.init) ?? $0.name) }.joined(separator: ", ")
            + (p.count > 3 ? " and \(p.count - 3)" : "")
    }

    private func lines(rows: Int, width: CGFloat) -> some View {
        Path { p in
            for i in 0..<rows {
                let y = top + (CGFloat(i) + 0.5) * rowHeight
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: width, y: y))
            }
        }
        .stroke(Theme.hairline, lineWidth: 3)
        .accessibilityHidden(true)
    }

    private func now(_ x: CGFloat, _ height: CGFloat) -> some View {
        // Set in place by a spacer, not an offset: scrolling to it goes by its real position.
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: max(x - 22, 0), height: 1)
            ZStack(alignment: .top) {
                Rectangle().fill(Theme.line).frame(width: 2, height: height)
                Text("Now").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accent)).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)).fixedSize()
            }
            .frame(width: 44)
            .id("now")
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func movable(_ s: WorkStep) -> some View {
        if drop != nil, s.itemID != nil, s.state != .done { card(s).draggable(s.id) } else { card(s) }
    }

    private func card(_ s: WorkStep) -> some View {
        let blocked = work.before(s.id).contains { $0.state == .late }
        let warn = s.state == .late || blocked
        return Button { openStep(s) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(Theme.caption.weight(.semibold)).foregroundStyle(s.state == .done ? Theme.inkSecondary : Theme.ink).lineLimit(2)
                    .minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                HStack(spacing: 3) {
                    if s.state == .done { Image(systemName: "checkmark") }
                    if s.state == .late { Image(systemName: "exclamationmark.triangle.fill") }
                    Text(s.state == .late ? "Was due \(s.date.map(shortDay) ?? "")" : blocked ? "Waiting" : s.date.map(shortDay) ?? "No date").lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(Theme.caption2).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(width: cardWidth, height: cardHeight, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(s.state == .done ? Theme.surfaceRaised : Theme.ground))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                .strokeBorder(warn ? Theme.warning : s.state == .done ? Theme.hairline : Theme.line,
                              style: StrokeStyle(lineWidth: warn ? 2 : 1.5, dash: blocked && s.state != .late ? [5, 4] : [])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(s))
    }

    private func spoken(_ s: WorkStep) -> String {
        var out = [s.title, s.area ?? ProductWork.unplaced]
        out.append(s.state == .done ? "Done" : s.state == .late ? "Late, was due \(s.date.map(shortDay) ?? "")" : s.date.map { "Due \(shortDay($0))" } ?? "No date")
        let before = work.before(s.id).map(\.title), after = work.after(s.id).map(\.title)
        if !before.isEmpty { out.append("Waits on \(NextStep.list(before))") }
        if !after.isEmpty { out.append("Holds up \(NextStep.list(after))") }
        return out.joined(separator: ". ")
    }

    /// Down the space beside the first step, along between two tracks, and into the second one, so it never crosses a step.
    @ViewBuilder private func arrow(_ w: Wait, _ t: TrackLayout, _ row: [String: Int]) -> some View {
        if let a = work.step(w.from), let b = work.step(w.to) {
            let start = CGPoint(x: x(a, t) + cardWidth, y: y(a, row)), end = CGPoint(x: x(b, t) - 2, y: y(b, row))
            let ca = t.column[a.id] ?? 0, cb = t.column[b.id] ?? 0
            let color: Color = !w.confirmed ? Theme.inkFaint : a.state == .late ? Theme.warning : Theme.line
            let points = Self.route(start, end, adjacent: cb == ca + 1, gap: gap, lane: rowHeight / 2)
            Path { p in
                p.move(to: points[0])
                for i in 1..<points.count - 1 { p.addArc(tangent1End: points[i], tangent2End: points[i + 1], radius: 8) }
                p.addLine(to: end)
            }
            .stroke(color, style: StrokeStyle(lineWidth: a.state == .late && w.confirmed ? 3 : 2, lineCap: .round, dash: w.confirmed ? [] : [4, 4]))
            .accessibilityHidden(true)
            Path { p in
                p.move(to: CGPoint(x: end.x + 1, y: end.y)); p.addLine(to: CGPoint(x: end.x - 8, y: end.y - 5)); p.addLine(to: CGPoint(x: end.x - 8, y: end.y + 5))
                p.closeSubpath()
            }
            .fill(color)
            .accessibilityHidden(true)
        }
    }

    static func route(_ a: CGPoint, _ b: CGPoint, adjacent: Bool, gap: CGFloat, lane: CGFloat) -> [CGPoint] {
        if adjacent, a.y == b.y { return [a, b] }
        let out = a.x + gap * 0.35, into = b.x - gap * 0.45
        if adjacent { return [a, CGPoint(x: out, y: a.y), CGPoint(x: out, y: b.y), b] }
        let between = b.y > a.y ? b.y - lane : b.y + lane
        return [a, CGPoint(x: out, y: a.y), CGPoint(x: out, y: between), CGPoint(x: into, y: between), CGPoint(x: into, y: b.y), b]
    }
}

// MARK: One step

/// A step, what it waits on, what waits on it, and whose area it is.
struct StepSheet: View {
    let stepID: String
    let project: String
    let push: (DeskRoute) -> Void
    /// Going through the page's list one after another (0.47). Nobody else's: one step, and it closes.
    @ObservedObject var runner = StepRunner()
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var leave
    @Environment(\.closeDetail) private var closeDetail
    @State private var said: ProjectStatus.Item?

    /// In the panel beside the page there's nothing to dismiss: the panel closes (0.33).
    private func dismiss() { if let closeDetail { closeDetail() } else { leave() } }

    var body: some View {
        let w = store.work(for: project)
        NavigationStack {
            ScrollView {
                if runner.run.ended { end }
                else if let id = runner.run.at, let gone = runner.run.left[id], gone.words != StepRun.done { left(gone) }
                else if let s = w.step(runner.run.at ?? stepID) { page(s, w).id(s.id) }
                else { Text("This isn't on the project any more.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(20) }
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
            .sheet(item: $said) { HeardContextSheet(item: $0, project: project).environmentObject(store).sheetStyle() }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }

    /// "2 of 3 late", back and next.
    @ViewBuilder private var steps: some View {
        if runner.run.isOn, runner.run.list.count > 1 || runner.run.ended {
            HStack(spacing: 8) {
                Text(runner.run.place).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: 8)
                Button { runner.earlier() } label: { Image(systemName: "chevron.left") }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().disabled(!runner.run.hasEarlier).accessibilityLabel("The one before")
                if !runner.run.ended { Button("Next") { runner.next() }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityHint("Leaves this one as it is") }
            }
        }
    }

    /// Gone from this project: moved, or off the plan.
    private func left(_ l: StepRun.Left) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            steps
            deskTitle(runner.run.entry?.title ?? "", l.words)
            if let u = l.undo, UndoCenter.shared.recent.contains(where: { $0.id == u }) { Button("Undo") { UndoCenter.shared.undo(u) }.buttonStyle(SecondaryButtonStyle()) }
        }
        .padding(20).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
    }

    private var end: some View {
        let done = runner.run.finished, late = runner.run.stillLate
        return VStack(alignment: .leading, spacing: 14) {
            steps
            deskTitle("That\u{2019}s the end of the list", "")
            DeskCard {
                if !done.isEmpty {
                    Text("\(done.count) done").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(done.map(\.title).joined(separator: "; ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    if !late.isEmpty { Divider().overlay(Theme.hairline) }
                }
                if !late.isEmpty {
                    Text("\(late.count) still late").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(late.map(\.title).joined(separator: "; ")).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                } else { Text("Nothing is late.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            FlowButtons {
                if let l = late.first { Button(late.count == 1 ? "Go to the one still late" : "Go to the first still late") { runner.show(l.id) }.buttonStyle(SmallButtonStyle(primary: true)) }
                Button("Close") { dismiss() }.buttonStyle(SmallButtonStyle(primary: late.isEmpty))
            }
        }
        .padding(20).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
    }

    /// Dealt with: the next one, or closed when it was opened by itself.
    private func dealt(_ s: WorkStep, _ words: String) { if runner.run.isOn { runner.finished(s.id, words) } else { dismiss() } }

    private func page(_ s: WorkStep, _ w: ProductWork) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            steps
            deskTitle(s.title, [s.state == .done ? "Done" : s.date.map { (s.state == .late ? "Was due " : "Due ") + shortDay($0) } ?? "No date", s.who].compactMap { $0 }.joined(separator: ". "))
            if let id = s.itemID, let it = store.project(named: project)?.items.first(where: { $0.id == id }) {
                MilestoneControls(item: it, step: s, project: project, done: { dealt(s, $0) }, resting: runner.resting && runner.run.left[s.id] != nil, reopened: { runner.reopened(s.id) },
                                  more: AnyView(Group { area(s, w); Divider().overlay(Theme.hairline); waitsRow(s, w) }), links: AnyView(links(s)))
            } else {
                Text("This date comes from Jira, so change it there. It updates with your next import.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                DeskCard { area(s, w); Divider().overlay(Theme.hairline); waitsRow(s, w) }
                FlowButtons { links(s) }
            }
            if w.waits.contains(where: { $0.to == s.id }) { DeskCard(title: "WAITS ON") { waits(s, w) } }
            let after = w.waits.filter { $0.from == s.id }.compactMap { x in w.step(x.to).map { (wait: x, step: $0) } }
            if !after.isEmpty {
                DeskCard(title: "HOLDS UP") {
                    ForEach(after, id: \.wait.id) { x in line(x.step, x.wait, w) }
                }
            }
            if let k = s.key {
                Button { dismiss(); push(.jiraItem(k)) } label: { Text("Open ") + store.jira.keyText(k) }.buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(20)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func links(_ s: WorkStep) -> some View {
        if let id = s.itemID { Button("Everything about it") { dismiss(); push(.thing("line", id.uuidString)) }.buttonStyle(SmallButtonStyle(primary: false)) }
        if let id = s.itemID, let it = store.project(named: project)?.items.first(where: { $0.id == id }), !it.sources.isEmpty {
            Button("What was said") { said = it }.buttonStyle(SmallButtonStyle(primary: false))
        }
        Button("Ask about this") {
            let about = AskAbout.milestone(s.title, on: store.project(named: project)?.name ?? project)
            dismiss()
            // Once this sheet is gone, or the conversation can't open on iPhone.
            Task { try? await Task.sleep(nanoseconds: 450_000_000); AskAnywhere.shared.start(store, about: about) }
        }
        .buttonStyle(SmallButtonStyle(primary: false))
    }

    private func area(_ s: WorkStep, _ w: ProductWork) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Team").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer(minLength: 12)
                if let id = s.itemID, !store.knowHow.areas.isEmpty {
                    Menu {
                        ForEach(store.knowHow.areas) { a in Button(a.name) { store.setArea(id, to: a.name, in: project) } }
                    } label: {
                        HStack(spacing: 4) { Text(s.area ?? ProductWork.unplaced).multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                    .accessibilityLabel("Team: \(s.area ?? "none"). Change it")
                } else { Text(s.area ?? ProductWork.unplaced).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44) }
            }
            if s.itemID == nil { Text("From its component in Jira.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    @ViewBuilder private func waits(_ s: WorkStep, _ w: ProductWork) -> some View {
        let list = w.waits.filter { $0.to == s.id }.compactMap { x in w.step(x.from).map { (wait: x, step: $0) } }
        ForEach(list, id: \.wait.id) { x in line(x.step, x.wait, w) }
    }

    /// What it waits on, in a line, with a way to add one.
    private func waitsRow(_ s: WorkStep, _ w: ProductWork) -> some View {
        let list = w.waits.filter { $0.to == s.id }.compactMap { x in w.step(x.from).map { (wait: x, step: $0) } }
        let words = list.isEmpty ? "Nothing yet" : list.count == 1 ? "1 thing" : "\(list.count) things"
        return HStack {
            Text("Waits on").font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            if s.state != .done, store.project(named: project) != nil {
            Menu {
                ForEach(w.areas) { a in
                    let open = a.steps.filter { o in o.state != .done && !w.goesInCircles(from: o.id, to: s.id) && !list.contains { $0.step.id == o.id } }
                    if !open.isEmpty {
                        Menu(a.name) { ForEach(open) { o in Button(o.title) { store.answerWaits([(o.id, s.id)], true, in: project) } } }
                    }
                }
            } label: {
                HStack(spacing: 4) { Text(words); Image(systemName: "plus").font(Theme.caption).accessibilityHidden(true) }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("Waits on \(words.lowercased()). Add what it waits on")
            } else { Text(words).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44) }
        }
    }

    private func line(_ s: WorkStep, _ x: Wait, _ w: ProductWork) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                Text([s.area, s.state == .done ? "done" : s.date.map { (s.state == .late ? "was due " : "due ") + shortDay($0) }, x.confirmed ? nil : "to check"].compactMap { $0 }.joined(separator: ", "))
                    .font(Theme.caption).foregroundStyle(s.state == .late ? Theme.warning : Theme.inkSecondary)
                if let h = x.heard { Text("\u{201C}\(h)\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
            Spacer()
            if !x.confirmed {
                Button("Yes") { store.answerWaits([(x.from, x.to)], true, in: project) }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                    .frame(minWidth: 44, minHeight: 44).accessibilityLabel("Yes, it waits on that: \(s.title)")
            }
            Button(x.confirmed ? "Remove" : "No") { store.answerWaits([(x.from, x.to)], false, in: project) }.font(Theme.callout).foregroundStyle(Theme.accentText)
                .frame(minWidth: 44, minHeight: 44).accessibilityLabel(x.confirmed ? "Remove: \(s.title)" : "No, it doesn't: \(s.title)")
        }
        .buttonStyle(.plain)
    }
}

// MARK: One area of a product

/// An area's part of one product: its steps in order, who's on it, what's open.
struct ProductAreaView: View {
    let project: String
    let areaID: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var step: WorkStep?
    @State private var said: ProjectStatus.Item?

    var body: some View {
        let w = store.work(for: project)
        ScrollView {
            if let a = w.areas.first(where: { $0.id == areaID }) { page(a, w) }
            else { Text("Nothing here now.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(20) }
        }
        .screenBackground()
        .navigationTitle(project).inlineTitle()
        .sheet(item: $step) { s in StepSheet(stepID: s.id, project: project, push: push).environmentObject(store).sheetStyle() }
        .sheet(item: $said) { HeardContextSheet(item: $0, project: project).environmentObject(store).sheetStyle() }
    }

    private func page(_ a: ProductWork.Area, _ w: ProductWork) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            deskTitle(a.name, a.id.isEmpty ? "On \(w.project). Tap a step to say whose it is." : "On \(w.project)")
            if !a.steps.isEmpty {
                DeskCard(title: "IN ORDER") {
                    ForEach(Array(a.steps.enumerated()), id: \.element.id) { i, s in stepRow(s, w, last: i == a.steps.count - 1) }
                }
            }
            if !a.id.isEmpty { who(a) }
            if !a.actions.isEmpty {
                DeskCard(title: "OPEN ACTIONS · \(a.actions.count)") {
                    ForEach(a.actions.prefix(15)) { ActionRow(item: $0.item, meeting: $0.meeting) }
                }
            }
            if !a.risks.isEmpty {
                DeskCard(title: "IN THE WAY · \(a.risks.count)") {
                    ForEach(a.risks.prefix(8)) { r in
                        Button { said = r } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.text).font(Theme.callout).foregroundStyle(Theme.ink)
                                Text(r.roamOwner.map { "\($0) has it" } ?? "No owner heard yet").font(Theme.caption).foregroundStyle(r.roamOwner == nil ? Theme.warning : Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows what was said")
                    }
                }
            }
            if store.knowHow.areas.contains(where: { $0.id == a.id }) {
                Button { push(.area(a.id)) } label: { PlaceRow(title: "\(a.name) on every project", detail: "Its people, how you do it, and all its open work", symbol: "person.3") }.buttonStyle(.plain)
            } else if !a.id.isEmpty {
                Button("Add \(a.name) to your teams") { store.addArea(a.name) }.buttonStyle(SecondaryButtonStyle())
                Text("It's a component in Jira. As one of your teams it can have people, a lead and notes.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(20)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func who(_ a: ProductWork.Area) -> some View {
        DeskCard(title: "PEOPLE") {
            if a.people.isEmpty { Text(a.open > 0 ? "Nobody has any of this yet." : "No one listed.").font(Theme.callout).foregroundStyle(a.open > 0 ? Theme.warning : Theme.inkSecondary) }
            ForEach(a.people) { p in
                Button { push(.person(p.name)) } label: {
                    HStack(spacing: 12) {
                        Face(worker: p)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GoesBy.shown(p.name)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(about(p, a)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func about(_ p: ProductWork.Worker, _ a: ProductWork.Area) -> String {
        if p.helping { return "From \(store.knowHow.area(of: p.name).first?.name ?? "another team"), helping here" }
        return store.knowHow.area(named: a.name)?.lead.map(KnowHow.plain) == p.id ? "Leads \(a.name)" : store.knowHow.area(of: p.name).isEmpty ? "Not in a team yet" : a.name
    }

    private func stepRow(_ s: WorkStep, _ w: ProductWork, last: Bool) -> some View {
        let before = w.before(s.id), after = w.after(s.id).filter { $0.areaID != s.areaID }
        let stuck = before.contains { $0.state == .late }
        return Button { step = s } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Image(systemName: s.state == .done ? "checkmark.circle.fill" : s.state == .late ? "exclamationmark.triangle.fill" : "circle")
                        .foregroundStyle(s.state == .late ? Theme.warning : s.state == .done ? Theme.inkSecondary : Theme.line).frame(height: 24)
                    if !last { Rectangle().fill(Theme.hairline).frame(width: 2).frame(maxHeight: .infinity) }
                }
                .frame(width: 24)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(s.state == .done ? "Done" : s.state == .late ? "Late, was due \(s.date.map(shortDay) ?? "")" : s.date.map { "Due \(shortDay($0))" } ?? "No date")
                        .font(Theme.caption).foregroundStyle(s.state == .late ? Theme.warning : Theme.inkSecondary)
                    ForEach(before) { b in
                        Text("Waits on \(b.title)\(b.areaID == s.areaID ? "" : ", from \(b.area ?? "another team")")").font(Theme.caption).foregroundStyle(stuck ? Theme.warning : Theme.inkSecondary)
                    }
                    ForEach(after) { a in Text("\(a.area ?? "Someone") needs it for \(a.title)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                .padding(.bottom, last ? 0 : 12)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("What it waits on, and whose team it is")
    }
}

// MARK: Who is on what

/// Areas down, products across: who has what, where nobody does, and who is stretched. A list on iPhone.
struct WhoOnWhat: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Row: Identifiable { var id: String; var name: String; var cells: [(project: String, area: ProductWork.Area)] }

    var body: some View {
        let all = store.products.map { store.work(for: $0.name) }.filter { w in w.areas.contains { !$0.id.isEmpty } }
        let rows = Self.rows(all, order: store.knowHow.areas)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle("Who is on what", Self.words(rows))
                if rows.isEmpty {
                    Text("It fills in once your teams have work on a project.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    Button("Set up your teams") { push(.people) }.buttonStyle(SmallButtonStyle(primary: true))
                } else if wide, !typeSize.isAccessibilitySize {
                    ScrollView(.horizontal) { grid(rows, all.map(\.project)) }
                } else {
                    ForEach(rows) { r in
                        DeskCard(title: r.name.uppercased()) { ForEach(r.cells, id: \.project) { c in cell(c.project, c.area, showProject: true) } }
                    }
                }
                Text("A dashed ring means they're helping from another team. The number is open work.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Who is on what")
    }

    private static func rows(_ all: [ProductWork], order: [FunctionalArea]) -> [Row] {
        var out: [Row] = []
        for w in all {
            for a in w.areas where !a.id.isEmpty {
                if let i = out.firstIndex(where: { $0.id == a.id }) { out[i].cells.append((w.project, a)) } else { out.append(Row(id: a.id, name: a.name, cells: [(w.project, a)])) }
            }
        }
        let ids = order.map(\.id)
        return out.sorted { x, y in
            let a = ids.firstIndex(of: x.id) ?? ids.count, b = ids.firstIndex(of: y.id) ?? ids.count
            return a != b ? a < b : x.name < y.name
        }
    }

    private static func words(_ rows: [Row]) -> String? {
        let bare = rows.flatMap { r in r.cells.filter { $0.area.people.isEmpty && $0.area.open > 0 }.map { "\(r.name) on \($0.project)" } }
        return bare.isEmpty ? nil : "Nobody has \(NextStep.list(Array(bare.prefix(3))))" + (bare.count > 3 ? ", and \(bare.count - 3) more." : ".")
    }

    private func grid(_ rows: [Row], _ projects: [String]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Color.clear.frame(width: 170, height: 1)
                ForEach(projects, id: \.self) { Text($0).font(Theme.heading()).foregroundStyle(Theme.ink).padding(.horizontal, 10) }
            }
            ForEach(rows) { r in
                GridRow {
                    Text(r.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 170, alignment: .leading)
                    ForEach(projects, id: \.self) { p in
                        if let c = r.cells.first(where: { $0.project == p }) { cell(p, c.area, showProject: false).frame(width: 190) } else { Color.clear.frame(width: 190, height: 1) }
                    }
                }
            }
        }
    }

    private func cell(_ project: String, _ a: ProductWork.Area, showProject: Bool) -> some View {
        let bare = a.people.isEmpty && a.open > 0
        return Button { push(.productArea(project, a.id)) } label: {
            HStack(spacing: 8) {
                if showProject { Text(project).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink); Spacer(minLength: 8) }
                if bare { Text("Nobody yet").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.warning) } else { Faces(people: a.people) }
                if !showProject { Spacer(minLength: 4) }
                Text("\(a.open)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, showProject ? 0 : 10)
            .frame(maxWidth: .infinity, minHeight: showProject ? 44 : 56)
            .background { if !showProject { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.surface) } }
            .overlay { if !showProject { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(bare ? Theme.warning : Theme.hairline, lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(a.name) on \(project). \(bare ? "Nobody yet" : Faces.words(a.people)). \(a.open) open")
    }
}

// MARK: A team that was a project

/// Puts a team's work on the products it's for, as that functional area. Nothing moves until the button; one Undo.
struct TeamMoveView: View {
    let name: String
    let done: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var area = ""
    @State private var main = ""
    @State private var lines: [TeamMove.Line] = []
    @State private var naming = false
    @State private var typed = ""

    private var others: [ProjectStatus] { store.products.filter { p in !(store.project(named: name).map { $0.id == p.id } ?? false) } }
    /// The user's areas, then Jira's components.
    private var choices: [String] { store.knowHow.areas.map(\.name) + store.knowHow.missing(components: store.jira.components) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle("\(name) is a team", "Its work goes to the projects it's for.")
                    DeskCard {
                        choice("Which team is it?", area.isEmpty ? "Choose" : area) {
                            ForEach(choices, id: \.self) { c in Button(c) { area = c } }
                            Divider()
                            Button("Another name…") { typed = area.isEmpty ? name : area; naming = true }
                        }
                        Divider().overlay(Theme.hairline)
                        choice("Mostly for", main.isEmpty ? "Choose" : main) {
                            ForEach(others) { p in Button(p.name) { main = p.name; fill() } }
                        }
                    }
                    if others.isEmpty { Text("There's no other project to move it to yet.").font(Theme.callout).foregroundStyle(Theme.warning) }
                    if !main.isEmpty { list }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    Button("Move them") { store.moveTeam(name, lines: lines, main: main, area: area); dismiss(); done(main) }
                        .buttonStyle(PrimaryButtonStyle()).disabled(area.isEmpty || main.isEmpty)
                    Text(area.isEmpty ? "Choose which team it is first." : main.isEmpty ? "Choose the project it's mostly for." : "One Undo puts it all back.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .padding(.horizontal, 20).padding(.vertical, 10).background(Theme.ground)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("The team's name", isPresented: $naming) {
                TextField("Operations", text: $typed)
                Button("Use it") { area = typed.trimmingCharacters(in: .whitespacesAndNewlines) }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear {
                guard area.isEmpty, main.isEmpty else { return }
                let words = Subject.Words(name)
                area = choices.first { words.name(Subject.key($0)) } ?? ""
                if others.count == 1 { main = others[0].name; fill() }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
    }

    private func fill() {
        guard let page = store.project(named: name) else { return }
        lines = TeamMove.lines(page, actions: store.work(for: name).areas.flatMap(\.actions), main: main, others: others)
    }

    private func choice(_ label: String, _ value: String, @ViewBuilder _ items: () -> some View) -> some View {
        HStack {
            Text(label).font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer()
            Menu { items() } label: {
                HStack(spacing: 4) { Text(value); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("\(label) \(value)")
        }
    }

    private func words(_ g: TeamMove.Goal) -> String { if case .project(let p) = g { return p }; return "The team" }

    @ViewBuilder private var list: some View {
        let groups = Dictionary(grouping: lines, by: \.goal)
        let order = groups.keys.sorted { a, b in a == .project(main) ? true : b == .project(main) ? false : words(a) < words(b) }
        ForEach(order, id: \.self) { g in
            let rows = groups[g] ?? []
            DeskCard(title: "\(words(g).uppercased()) · \(rows.count)") {
                ForEach(rows) { l in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.text).font(Theme.callout).foregroundStyle(Theme.ink)
                            Text([l.kind, l.why].filter { !$0.isEmpty }.joined(separator: ". ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        Menu {
                            ForEach(others) { p in Button(p.name) { set(l.id, .project(p.name)) } }
                            Divider()
                            Button("Stays with the team") { set(l.id, .team) }
                        } label: { Text("Change").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                        .accessibilityLabel("Change where this goes: \(l.text)")
                    }
                }
            }
        }
        Text(lines.contains { $0.goal == .team }
             ? "What stays is kept under \(area.isEmpty ? "the team" : area), apart from your projects."
             : "\(name) stops being a project. Meetings that still use the name land on \(main).")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    private func set(_ id: UUID, _ g: TeamMove.Goal) { if let i = lines.firstIndex(where: { $0.id == id }) { lines[i].goal = g; lines[i].why = "" } }
}

// MARK: Jira's components

/// Components in Jira that aren't one of the user's areas yet.
struct ComponentsAsAreas: View {
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let missing = store.knowHow.missing(components: store.jira.components)
        if !missing.isEmpty {
            DeskCard(title: "FROM JIRA") {
                Text("Your Jira components can be teams too. Add the ones you use.").font(Theme.callout).foregroundStyle(Theme.ink)
                FlowButtons {
                    ForEach(missing.prefix(12), id: \.self) { c in
                        Button { store.addArea(c) } label: { Label(c, systemImage: "plus") }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Add \(c)")
                    }
                }
                if missing.count > 12 { Text("And \(missing.count - 12) more.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
        }
    }
}
