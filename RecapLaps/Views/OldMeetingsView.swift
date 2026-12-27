import SwiftUI
import UniformTypeIdentifiers

/// Bringing in old meetings (0.30, approved 2026-12-27): the list, the long ones to check, then reading them into projects, or not.
struct OldMeetingsView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var picking = false
    @State private var plans: [OldPlan] = []
    @State private var source = ""
    @State private var problem: String?
    @State private var reading = false
    @State private var checking: String?
    @State private var added: Int?
    @State private var allLong = false

    var body: some View {
        ScrollView {
            Group {
                if plans.isEmpty { choose.frame(maxWidth: 640, alignment: .leading) } else if wide {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 14) { list }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 14) { side }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) { if added != nil || checking != nil { side } else { list } }
                }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .data]) { read($0) }
        .task { if Demo.isOn, Demo.screen.hasPrefix("oldmeetings"), plans.isEmpty { demo() } }
    }

    /// What the list leads to: a long one to look at, or what's next once they're in. Beside the list on iPad and Mac.
    @ViewBuilder private var side: some View {
        if let added { OldMeetingsDone(added: added, push: push) } else if let id = checking, let i = plans.firstIndex(where: { $0.id == id }) {
            OldSplitView(plan: $plans[i]) { withAnimation { checking = wide ? plans.first { $0.toCheck && !$0.checked }?.id : nil } }
        } else {
            Text("Choose Check beside a long one to see where it could be split.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(.top, 60)
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 16) {
        deskTitle("Bring in old meetings", "From Plaud or another recorder")
        Text("Choose the file with your old meetings. Nothing is added until you've looked it over, and one Undo takes them all out again.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        if reading { HStack(spacing: 10) { ProgressView().tint(Theme.accentText); Text("Reading it\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } } else {
            Button { picking = true } label: { Label("Choose the file", systemImage: "doc").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
        }
        if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        Text("They stay on your devices, like meetings recorded here. Splitting long recordings uses your calendar, on this \(Platform.deviceWord).").font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        OldReadCard()
        }
    }

    @ViewBuilder private var list: some View {
        let check = plans.filter(\.toCheck), rest = plans.filter { !$0.toCheck }
        deskTitle("\(plans.count) old meetings", span)
        if !check.isEmpty, added == nil {
            DeskCard(title: "LONG ONES TO CHECK · \(check.filter { !$0.checked }.count)") {
                ForEach(allLong ? check : Array(check.prefix(6))) { p in
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.recording.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                            Text("\(ShelfView.day(p.recording.start)), \(Self.length(p.recording.seconds)). " + Self.guess(p))
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        Button(p.checked ? "Change" : "Check") { withAnimation { checking = p.id } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Check \(p.recording.title)")
                    }
                }
                if check.count > 6, !allLong { Button("Show \(check.count - 6) more") { withAnimation { allLong = true } }.buttonStyle(SmallButtonStyle(primary: false)) }
                Text("Any you don't check go in as suggested.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        let shown = added == nil ? rest : plans.sorted { $0.recording.start > $1.recording.start }
        if !shown.isEmpty {
            DeskCard(title: added == nil ? "READY · \(rest.count)" : "MONTHS") {
                ForEach(months(shown), id: \.name) { m in
                    Divider().overlay(Theme.hairline)
                    let on = m.ids.allSatisfy { id in plans.first { $0.id == id }?.on == true }
                    Button { set(m.ids, !on) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(m.ids.count == 1 ? "1 meeting" : "\(m.ids.count) meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(added != nil).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        if added == nil {
            Button { bring() } label: { Text("Bring them in").frame(maxWidth: wide ? nil : .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(!plans.contains(where: \.on))
        }
    }

    private var span: String {
        let d = plans.map(\.recording.start)
        guard let a = d.min(), let b = d.max() else { return "" }
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "From \(source), \(a.formatted(f)) to \(b.formatted(f))"
    }

    static func guess(_ p: OldPlan) -> String {
        let n = p.meetingCount
        if !p.on || n == 0 { return "Left out" }
        if p.checked { return n == 1 ? "One meeting" : "\(n) meetings" }
        return (n == 1 ? "Looks like one" : "Looks like \(n) meetings") + (p.parts.contains { !$0.on } ? ", then the recorder was left on" : "")
    }

    static func length(_ s: Double) -> String {
        let m = Int((s / 60).rounded())
        let hours: Int = m / 60, left: Int = m % 60
        if hours == 0 { return "\(m) min" }
        return left == 0 ? "\(hours) h" : "\(hours) h \(left) min"
    }

    private func months(_ list: [OldPlan]) -> [(name: String, ids: [String])] {
        var out: [(name: String, ids: [String])] = []
        for p in list {
            let n = p.recording.start.formatted(.dateTime.month(.wide).year())
            if let i = out.firstIndex(where: { $0.name == n }) { out[i].ids.append(p.id) } else { out.append((n, [p.id])) }
        }
        return out
    }

    private func set(_ ids: [String], _ on: Bool) { for i in plans.indices where ids.contains(plans[i].id) { plans[i].on = on } }

    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        reading = true
        problem = nil
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            if scoped { url.stopAccessingSecurityScopedResource() }
            await take(data ?? Data())
            reading = false
        }
    }

    private func take(_ data: Data) async {
        do {
            let file = try await Task.detached(priority: .userInitiated) { try OldMeetingsFile.read(data) }.value
            let starts = file.meetings.map(\.start)
            let events = starts.isEmpty ? [] : CalendarReminders.shared.meetings(from: starts.min()!.addingTimeInterval(-3600), to: starts.max()!.addingTimeInterval(12 * 3600))
            source = file.from
            plans = await Task.detached(priority: .userInitiated) {
                file.meetings.map { r in OldPlan.plan(r, calendar: events.filter { abs($0.start.timeIntervalSince(r.start)) < 12 * 3600 }) }
            }.value
            if wide { checking = plans.first(where: \.toCheck)?.id }
        } catch { problem = OldMeetingsFile.words(error) }
    }

    private func bring() {
        added = store.bringIn(plans, from: source).count
        checking = nil
        TubeDrums.play(.done)
    }

    private func demo() {
        source = "Plaud"
        plans = Demo.oldRecordings.map { OldPlan.plan($0) }
        if wide || Demo.screen == "oldmeetings-split" { checking = plans.first { $0.parts.count > 1 }?.id }
        if Demo.screen == "oldmeetings-done" { bring() }
    }
}

/// One long recording: where it's cut, and why. Cuts come out with Join.
struct OldSplitView: View {
    @Binding var plan: OldPlan
    let done: () -> Void
    @State private var renaming: UUID?
    @State private var typed = ""

    var body: some View {
        let n = plan.parts.filter(\.on).count
        deskTitle(n == 1 ? "One meeting" : "One recording, \(n) meetings?", when(0, plan.recording.seconds, day: true))
        GeometryReader { g in
            let all = max(plan.parts.last?.to ?? 1, 1)
            ZStack(alignment: .leading) {
                ForEach(Array(plan.parts.enumerated()), id: \.element.id) { i, p in
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.accentText.opacity(!p.on ? 0.08 : i % 2 == 0 ? 0.3 : 0.48))
                        .frame(width: max(6, CGFloat((p.to - p.from) / all) * g.size.width - 6), height: 44).offset(x: CGFloat(p.from / all) * g.size.width + 3)
                    if i > 0 {
                        let middle: Double = (plan.parts[i - 1].to + p.from) / 2
                        Capsule().fill(Theme.accentText).frame(width: 3, height: 62).offset(x: CGFloat(middle / all) * g.size.width)
                    }
                }
            }
        }
        .frame(height: 62).accessibilityHidden(true)
        ForEach(Array(plan.parts.enumerated()), id: \.element.id) { i, p in
            if i > 0 {
                HStack {
                    Text(p.why).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Join") { withAnimation { plan.join(p.id) } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Join \(p.title) with the one before")
                }
                .padding(.horizontal, 4)
            }
            DeskCard {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.on ? p.title : "The recorder was left on").font(Theme.heading()).foregroundStyle(p.on ? Theme.ink : Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        Text(when(p.from, p.to) + (p.on ? "" : ". Stays out")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 8)
                    if plan.parts.count > 1 {
                        Button(p.on ? "Leave out" : "Keep it") { withAnimation { plan.parts[i].on.toggle() } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("\(p.on ? "Leave out" : "Keep") \(when(p.from, p.to))")
                    }
                    if p.on { Button("Rename") { typed = p.title; renaming = p.id }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44) }
                }
                Text(opening(p)).font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            }
        }
        Button { plan.checked = true; done() } label: { Text(n == 1 ? "Yes, one meeting" : "Yes, \(n) meetings").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(n == 0)
        if plan.parts.count > 1 { Button { plan.keepWhole(); plan.checked = true; done() } label: { Text("Keep it as one").frame(maxWidth: .infinity) }.buttonStyle(SecondaryButtonStyle()) }
        Button(plan.on ? "Leave this one out" : "Bring this one in") { plan.on.toggle(); plan.checked = true; done() }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            .alert("Name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $typed)
                Button("Save") {
                    let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let i = plan.parts.firstIndex(where: { $0.id == renaming }), !t.isEmpty { plan.parts[i].title = t }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
    }

    /// The first words said, to tell the parts apart.
    private func opening(_ p: OldPlan.Part) -> String {
        "\u{201C}" + plan.recording.speech.filter { $0.s >= p.from - 0.5 && $0.s < p.to }.prefix(3).map(\.t).joined(separator: " ").prefix(140) + "\u{201D}"
    }

    private func when(_ a: Double, _ b: Double, day: Bool = false) -> String {
        let s = plan.recording.start, t = Date.FormatStyle.dateTime.hour().minute()
        return (day ? s.formatted(.dateTime.month(.abbreviated).day()) + ", " : "") + "\(s.addingTimeInterval(a).formatted(t)) to \(s.addingTimeInterval(b).formatted(t))"
    }
}

/// They're in: what works now, and reading them into projects when the user wants it.
struct OldMeetingsDone: View {
    let added: Int
    let push: (DeskRoute) -> Void

    var body: some View {
        deskTitle(added == 0 ? "They were in already" : "They're in", added == 0 ? "Nothing was added twice." : "\(added) meeting\(added == 1 ? "" : "s"), on the days they happened")
        DeskCard(title: "YOU CAN ALREADY") {
            Divider().overlay(Theme.hairline)
            Text("Search and ask about them").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44)
            Divider().overlay(Theme.hairline)
            Button { push(.allMeetings) } label: {
                HStack { Text("See them in Meetings").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText); Spacer() }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        OldReadCard()
    }
}

struct OldReadCard: View {
    @State private var off: Set<String> = []
    @State private var later = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var reader = OldMeetingReader.shared

    var body: some View {
        let groups = store.unreadOld, ids = groups.filter { !off.contains($0.project) }.flatMap(\.ids)
        if reader.isReading {
            DeskCard(title: "READING THEM INTO YOUR PROJECTS") {
                ProgressView(value: Double(reader.done), total: Double(max(reader.total, 1))).tint(Theme.line)
                Text("\(reader.done) of \(reader.total). Keep Jonas open; you can use it meanwhile.").font(Theme.callout).foregroundStyle(Theme.ink)
                Button("Stop") { reader.stop() }.buttonStyle(SmallButtonStyle(primary: false))
            }
        } else if !groups.isEmpty, !later {
            DeskCard(title: "LET JONAS READ THEM INTO YOUR PROJECTS?") {
                Text("Adds decisions, dates and history to each project. Uses your AI key, about two calls a meeting. Old actions stay out of Today.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                ForEach(groups, id: \.project) { g in
                    let on = !off.contains(g.project)
                    Divider().overlay(Theme.hairline)
                    Button { if on { off.insert(g.project) } else { off.remove(g.project) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.project).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(g.ids.count == 1 ? "1 meeting" : "\(g.ids.count) meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
                HStack(spacing: 10) {
                    if !ids.isEmpty { Button("Read these \(ids.count)") { reader.read(ids, store: store) }.buttonStyle(SmallButtonStyle(primary: true)) }
                    Button("Not now") { withAnimation { later = true } }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if let p = reader.problem { Text(p).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}
