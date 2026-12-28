import SwiftUI

/// Plan backwards from a date (0.41, drawing approved 2026-12-28).
struct PlanBackPage: View {
    let project: String
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var planner = Planner.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @State private var goal = ""
    @State private var other = false
    @State private var typed = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 28, to: Date()) ?? Date()
    @State private var asking = false
    @State private var way = ""
    @State private var telling: Tell?

    #if os(macOS)
    private var side: Bool { true }
    #else
    private var side: Bool { wide || width == .regular }
    #endif
    private var plan: BackPlan? { planner.project == project ? planner.plan : nil }
    private var goals: [MilestoneOrder.Row] { MilestoneOrder.rows(store.project(named: project)?.open(.milestone) ?? []) }
    private var chosen: String { other ? typed.trimmingCharacters(in: .whitespacesAndNewlines) : goal }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle(plan == nil ? "Plan backwards" : "Plan \(project) backwards", wide: side)
                if let p = plan { result(p) } else { start }
                if let e = planner.problem { Text(e).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, side ? 28 : 18).padding(.vertical, 14)
            .frame(maxWidth: 1140, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground().deskPageTitle("Plan backwards")
        .sheet(item: $telling) { t in TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle() }
    }

    // MARK: From what, by when

    @ViewBuilder private var start: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What has to be ready, and by when?").font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            FlowButtons {
                ForEach(goals.prefix(8), id: \.item.id) { r in
                    let t = ProjectLine.title(r.item.text)
                    chip(t + (r.due.map { ", " + short($0) } ?? ""), on: !other && goal == t) { goal = t; other = false; if let d = r.due, d > Date() { date = d } }
                }
                chip("Something else", on: other) { other = true }
            }
            if other {
                TextField("What has to be ready", text: $typed).textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 15).frame(minHeight: 52)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            }
            DatePicker("By", selection: $date, in: Date()..., displayedComponents: .date).font(Theme.Pic.text)
            if planner.working {
                HStack(spacing: 10) { ProgressView(); Text("Going through \(project)\u{2019}s records").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44)
            } else {
                Button("Work out the steps") { let g = chosen; Task { await planner.make(g, by: date, in: project, store: store) } }.buttonStyle(SmallButtonStyle(primary: true)).disabled(chosen.isEmpty)
            }
        }
        .glassCard()
    }

    private func chip(_ t: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(Theme.Pic.subStrong).foregroundStyle(on ? Theme.onButton : Theme.link).multilineTextAlignment(.leading).padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(on ? Theme.button : Theme.selected))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    // MARK: The plan

    @ViewBuilder private func result(_ p: BackPlan) -> some View {
        let new = p.steps.filter { $0.itemID == nil }.count, g = p.steps.first { $0.id == p.goal }
        Text("From \(g?.title ?? "the goal"), \(short(p.goalDate)). \(p.steps.count) steps\(new > 0 ? ", \(new) of them new" : "").").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        if side {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) { steps(p); use(p) }
                VStack(alignment: .leading, spacing: 14) { fit(p); questions(p) }.frame(width: 330)
            }
        } else { fit(p); questions(p); steps(p); use(p) }
    }

    @ViewBuilder private func fit(_ p: BackPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Pic(p.fits ? .check : .warn, 20, color: p.fits ? Theme.live : Theme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.fits ? "It fits" : "It\u{2019}s \(BackPlan.length(p.short)) short").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(p.late.map { "\($0.title) takes \($0.words) and should have started \(short($0.start))." } ?? "The first step starts \(p.steps.map(\.start).min().map(short) ?? "soon").")
                        .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if planner.working { HStack(spacing: 10) { ProgressView(); Text("Looking for another way").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44) }
            else {
                FlowButtons {
                    if !p.fits {
                        Button("Move it to \(short(p.goalThatFits()))") { planner.change { $0.goalDate = p.goalThatFits() } }.buttonStyle(SmallButtonStyle(primary: true))
                        if let s = p.canShorten { Button("Shorten \(s.title) to \(BackPlan.length(s.days - p.short))") { planner.change { $0.setDays(s.id, s.days - p.short) } }.buttonStyle(SmallButtonStyle(primary: false)) }
                    }
                    Button("Show me another way") { asking.toggle() }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if asking {
                    TextField("What could change? Like: run the test and the training together", text: $way, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain)
                        .padding(.horizontal, 15).padding(.vertical, 10).frame(minHeight: 52)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                    Button("Work it out again") {
                        let w = way.trimmingCharacters(in: .whitespacesAndNewlines), name = p.steps.first { $0.id == p.goal }?.title ?? "the goal"
                        Task { await planner.make(name, by: p.goalDate, in: project, words: w.isEmpty ? "another way that fits: do steps side by side where that's safe, and say in \"why\" what changed" : w, store: store); asking = false; way = "" }
                    }
                    .buttonStyle(SmallButtonStyle(primary: true))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private func questions(_ p: BackPlan) -> some View {
        ForEach(p.questions) { q in
            VStack(alignment: .leading, spacing: 10) {
                Text(q.text).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Text("I couldn\u{2019}t find it in your meetings or Jira.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    ForEach(q.choices, id: \.self) { c in Button(c) { if let d = BackPlan.days(c) { planner.change { $0.setDays(q.step, d) } } }.buttonStyle(SmallButtonStyle(primary: false)) }
                    if let who = q.ask, !store.isMe(who) {
                        Button("Ask \(Tell.first(who))") { telling = Tell(who: who, project: project, words: "\(Tell.first(who)), quick one for \(project). \(q.text)", subject: project) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }

    private func steps(_ p: BackPlan) -> some View {
        let from = min(p.steps.map(\.start).min() ?? Date(), Date()), to = max(p.steps.map(\.end).max() ?? p.goalDate, p.goalDate)
        return VStack(alignment: .leading, spacing: 10) {
            Text("LAST STEP FIRST").sectionLabel()
            VStack(spacing: 10) {
                ForEach(Array(p.steps.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    row(s, goal: s.id == p.goal, from: from, to: to)
                }
            }
            .glassCard()
        }
    }

    private func row(_ s: BackPlan.Step, goal: Bool, from: Date, to: Date) -> some View {
        let late = s.start < Calendar.current.startOfDay(for: Date()), same = Calendar.current.isDate(s.start, inSameDayAs: s.end)
        let when = same ? short(s.end) : "\(short(s.start)) to \(short(s.end))"
        let why = [goal && s.days == 1 ? "" : s.words, s.why].filter { !$0.isEmpty }.joined(separator: ", ")
        return Menu {
            ForEach([1, 2, 3, 5, 10, 15, 20, 30], id: \.self) { d in Button("Takes \(BackPlan.length(d))") { planner.change { $0.setDays(s.id, d) } } }
            if !goal { Divider(); Button("Leave it out", role: .destructive) { planner.change { p in p.steps.removeAll { $0.id == s.id }; for i in p.steps.indices { if p.steps[i].waitsOn.contains(s.id) { p.steps[i].waitsOn = p.steps[i].waitsOn.filter { $0 != s.id } + s.waitsOn } } } } }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(s.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Text(when).font(Theme.Pic.text).foregroundStyle(late ? Theme.warning : Theme.link).fixedSize()
                }
                Text(why + (s.itemID == nil ? ". New" : "") + (late ? ". Should have started \(short(s.start))" : "")).font(late ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(late ? Theme.warning : Theme.inkSecondary)
                bar(s, late: late, from: from, to: to)
            }
            .multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).menuOrder(.fixed)
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(s.title), \(when). \(why)\(late ? ". Should have started already" : "")").accessibilityHint("Changes how long it takes")
    }

    private func bar(_ s: BackPlan.Step, late: Bool, from: Date, to: Date) -> some View {
        let all = max(to.timeIntervalSince(from) + 86_400, 86_400)
        let a = s.start.timeIntervalSince(from) / all, b = (s.end.timeIntervalSince(from) + 86_400) / all, now = Date().timeIntervalSince(from) / all
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceRaised)
                Capsule().fill(late ? Theme.warning : s.from == .guess ? Theme.link.opacity(0.45) : Theme.link).frame(width: max(8, g.size.width * CGFloat(b - a))).offset(x: g.size.width * CGFloat(max(0, a)))
                Rectangle().fill(Theme.ink).frame(width: 2, height: 18).offset(x: g.size.width * CGFloat(min(max(0, now), 1)))
            }
        }
        .frame(height: 12).padding(.top, 5).accessibilityHidden(true)
    }

    private func use(_ p: BackPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tap a step to change how long it takes. The ones before it move too. Lighter bars are my guesses. Weekends are out; I don\u{2019}t know your holidays.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                Button("Use these dates") { store.use(p, in: project); planner.clear(); dismiss() }.buttonStyle(SmallButtonStyle(primary: true)).disabled(planner.working)
                Button("Not now") { planner.clear() }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }
}
