import SwiftUI

extension MeetingStore {
    var hasSharedMeetings: Bool { activeMeetings.contains { MeetingLibrary.projects(of: $0).count > 1 } }

    /// Dated open work on every product, with whose it is.
    func wanted() -> [AcrossProjects.Wanted] { once("wanted") { workOutWanted() } }
    private func workOutWanted() -> [AcrossProjects.Wanted] {
        products.flatMap { p -> [AcrossProjects.Wanted] in
            let w = work(for: p.name)
            var out: [AcrossProjects.Wanted] = []
            for s in w.steps where s.state != .done { if let who = s.who, let d = s.date { out.append(.init(name: who, project: p.name, what: s.title, date: d)) } }
            for a in w.areas.flatMap(\.actions) {
                // An action from a combined meeting counts on each of its projects until it's put on one; that isn't being in two places.
                guard a.item.projects(in: a.meeting).count == 1, let d = ActionDue.date(from: a.item.due, meetingDate: a.meeting.startedAt) else { continue }
                let me = AppSettings.userName.trimmingCharacters(in: .whitespaces)
                let who = a.item.mine == true ? (me.isEmpty ? "You" : me) : a.item.owner.map { MeetingFocus.matchPerson($0, people: people)?.name ?? $0 } ?? ""
                if !who.isEmpty { out.append(.init(name: who, project: p.name, what: a.item.text, date: d)) }
            }
            return out
        }
    }
}

/// Across projects (0.15): in place of the Shared capacity list.
struct AcrossProjectsView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var earlier = false

    var body: some View {
        let pulls = AcrossProjects.pulls(store.wanted())
        let shared = store.activeMeetings.filter { MeetingLibrary.projects(of: $0).count > 1 }.sorted { $0.startedAt > $1.startedAt }
        let loose = AcrossProjects.loose(store.activeMeetings, pages: store.projects)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Across projects")
                Text(AcrossProjects.words(pulls, isMe: { store.isMe($0) })).font(Theme.body).foregroundStyle(Theme.ink)
                if wide, !pulls.isEmpty, !loose.isEmpty {
                    HStack(alignment: .top, spacing: 14) { pulled(pulls); unplaced(loose) }
                } else {
                    if !pulls.isEmpty { pulled(pulls) }
                    if !loose.isEmpty { unplaced(loose) }
                }
                if let m = shared.first { last(m) }
                if shared.count > 1 {
                    DisclosureGroup(isExpanded: $earlier) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(shared.dropFirst()) { m in
                                Button { push(.meeting(m.id)) } label: { PlaceRow(title: m.title, detail: "\(ShelfView.day(m.startedAt)), \(NextStep.list(MeetingLibrary.projects(of: m)))") }.buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 10)
                    } label: { Text("Earlier combined meetings, \(shared.count - 1)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                    .tint(Theme.accentText)
                }
                if !shared.isEmpty {
                    Button { push(.shelf(MeetingLibrary.Kind.projects.rawValue, MeetingLibrary.shared)) } label: {
                        PlaceRow(title: "Everything still open and decided", detail: "From every combined meeting, as one list", symbol: "list.bullet")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Across projects")
    }

    private func pulled(_ pulls: [AcrossProjects.Pull]) -> some View {
        DeskCard(title: "PULLED TWO WAYS") {
            ForEach(pulls.prefix(6)) { p in
                Button { push(.person(p.name)) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Face(worker: .init(name: p.name, helping: false))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(store.isMe(p.name) ? "You" : p.name), \(days(p))").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            ForEach(p.items, id: \.project) { i in Text("\(i.project): \(i.what)").font(Theme.caption).foregroundStyle(Theme.warning).lineLimit(2) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens what they have")
            }
            if pulls.count > 6 { Text("\(pulls.count - 6) more.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    private func days(_ p: AcrossProjects.Pull) -> String {
        let a = ShelfView.day(p.from), b = ShelfView.day(p.to)
        return a == b ? a : "\(a) to \(b)"
    }

    private func unplaced(_ loose: [(meeting: Meeting, item: ActionItem)]) -> some View {
        DeskCard(title: "NOT ON A PROJECT YET") {
            ForEach(loose.prefix(4), id: \.item.id) { l in
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.item.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text([l.item.mine == true ? "You" : l.item.owner, "from \(l.meeting.title)"].compactMap { $0 }.joined(separator: ", ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    FlowButtons {
                        ForEach(MeetingLibrary.projects(of: l.meeting), id: \.self) { p in
                            Button(p) { store.updateAction(meetingID: l.meeting.id, actionID: l.item.id, label: "Moved to \(p)") { $0.project = p } }
                                .buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Put it on \(p)")
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            if loose.count > 4 { Text("\(loose.count - 4) more after these.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    @ViewBuilder private func last(_ m: Meeting) -> some View {
        let parts = AcrossProjects.split(m, pages: store.projects)
        HStack(alignment: .firstTextBaseline) {
            Text("\(m.title), \(ShelfView.day(m.startedAt))").font(Theme.heading()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button("Open") { push(.meeting(m.id)) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Open \(m.title)")
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(parts) { part($0) }
        }
        Text("Each project's lines are on its own page too.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    private func part(_ p: AcrossProjects.Part) -> some View {
        DeskCard {
            if p.project.isEmpty {
                Text("Not about one project").font(Theme.heading()).foregroundStyle(Theme.ink)
            } else {
                Button { push(.project(p.project)) } label: {
                    HStack {
                        Text(p.project).font(Theme.heading()).foregroundStyle(Theme.ink)
                        Spacer(minLength: 6)
                        if let l = store.project(named: p.project)?.level { StatusPill(level: l) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the project")
            }
            if p.lines.isEmpty { Text("Mentioned, with nothing new.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(p.lines) { l in
                VStack(alignment: .leading, spacing: 1) {
                    Text(BriefCard.markdown(l.text)).font(Theme.callout).foregroundStyle(Theme.ink)
                    if !l.note.isEmpty { Text(l.note).font(Theme.caption).foregroundStyle(l.late ? Theme.warning : Theme.inkSecondary) }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
            if p.more > 0 { Text("\(p.more) more on its page.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }
}
