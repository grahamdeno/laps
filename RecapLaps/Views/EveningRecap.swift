import SwiftUI

// The end of the day (0.77, drawing 96, approved 2026-12-31): what today's meetings put on the user, what other people said they would do, and what went by that's worth knowing. Worked out on the device; only "Worth
// knowing" comes from the day's story.

struct DayRecap {
    struct Row: Identifiable { var item: ActionItem; var meeting: Meeting; var id: UUID { item.id } }
    /// Today's meetings, and how many still have no summary.
    var held = 0
    var unwritten = 0
    var yours: [Row] = []
    var theirs: [Row] = []
    var worth: [DayStory.Worth] = []
    var isEmpty: Bool { yours.isEmpty && theirs.isEmpty && worth.isEmpty }

    var saved: String {
        guard held > 0 else { return "No meetings recorded today" }
        return (held == 1 ? "1 meeting" : "\(held) meetings") + (unwritten == 0 ? (held == 1 ? ", saved" : ", all saved") : ", all recorded. \(unwritten) still being written up")
    }
    static func title(_ n: Int) -> String { n == 0 ? "From today\u{2019}s meetings. Nothing new is on you." : n == 1 ? "Before you stop: 1 thing is new on you." : "Before you stop: \(n) things are new on you." }
}

extension MeetingStore {
    func dayRecap(_ now: Date) -> DayRecap {
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-4 * 3600)), known = Set(knownTerms)
        let today = keptMeetings.filter { $0.startedAt >= from && $0.startedAt <= now && !$0.isOwn && $0.given == nil }.sorted { $0.startedAt < $1.startedAt }
        var r = DayRecap(held: today.count, unwritten: today.filter { $0.summary == nil }.count)
        for m in today {
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe {
                if a.mine == true { r.yours.append(.init(item: a, meeting: m)) } else if follows(a, in: m), !MeetingStore.isNobodys(a) { r.theirs.append(.init(item: a, meeting: m)) }
            }
        }
        r.worth = (story(now)?.worth ?? []).filter { !known.contains($0.title.trimmingCharacters(in: CharacterSet(charactersIn: " \u{201C}\u{201D}\"")).lowercased()) }
        return r
    }

    /// "That's right": what's on the page is kept, as it is when a meeting is gone through.
    func keepRecap(_ r: DayRecap, now: Date) {
        let ids = (r.yours + r.theirs).map(\.id).filter { !ranking.decided.contains($0) }
        if !ids.isEmpty { decide(ids, label: ids.count == 1 ? "Kept 1 action" : "Kept \(ids.count) actions") }
        // What was on the page, so a meeting after it brings only what's new (0.77.1).
        let was = UserDefaults.standard.stringArray(forKey: "recapKept") ?? []
        var keep: [String] = was.first == Self.storyDay(now) ? was : [Self.storyDay(now)]
        for x in r.yours + r.theirs { keep.append(x.id.uuidString) }
        for w in r.worth { keep.append(w.title) }
        UserDefaults.standard.set(keep, forKey: "recapKept")
        objectWillChange.send()
    }
    /// The day's, without what was already said yes to.
    func newRecap(_ now: Date) -> DayRecap {
        let was = UserDefaults.standard.stringArray(forKey: "recapKept") ?? []
        var r = dayRecap(now)
        guard was.first == Self.storyDay(now) else { return r }
        let seen = Set(was.dropFirst())
        r.yours.removeAll { seen.contains($0.id.uuidString) }; r.theirs.removeAll { seen.contains($0.id.uuidString) }; r.worth.removeAll { seen.contains($0.title) }
        return r
    }
}

struct EveningRecap: View {
    let recap: DayRecap
    let now: Date
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var all = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !recap.yours.isEmpty {
                part("YOU SAID YOU WOULD") {
                    ForEach(Array(recap.yours.enumerated()), id: \.element.id) { n, r in
                        if n > 0 { hair }
                        FrontRow(title: r.item.text, under: under(r), step: "Not me", open: { push(.sheet(r.id)) }, act: { notMe(r) })
                    }
                }
            }
            if !recap.theirs.isEmpty {
                part("THEY SAID THEY WOULD") {
                    ForEach(Array(recap.theirs.prefix(all ? 40 : 4).enumerated()), id: \.element.id) { n, r in
                        if n > 0 { hair }
                        FrontRow(title: "\(FrontLines.short(r.item.owner ?? "")): \(Tell.lower(r.item.text))", under: under(r), open: { push(.sheet(r.id)) })
                    }
                    if recap.theirs.count > 4 { hair; WordButton(all ? "Show fewer" : "\(recap.theirs.count - 4) more") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } } }
                }
            }
            if !recap.worth.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    PicLabel("WORTH KNOWING").accessibilityAddTraits(.isHeader)
                    ForEach(recap.worth) { w in worth(w) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private func part<C: View>(_ t: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) { PicLabel(t).accessibilityAddTraits(.isHeader); card(rows) }
    }
    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { c() }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)).overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private func under(_ r: DayRecap.Row) -> String {
        FrontLines.due(ActionDue.date(from: r.item.due, meetingDate: r.meeting.startedAt), now: now) + ". " + r.meeting.title
    }

    private func notMe(_ r: DayRecap.Row) {
        withAnimation(.easeOut(duration: 0.2)) {
            store.updateAction(meetingID: r.meeting.id, actionID: r.id, label: "Not mine: \(UndoWords.short(r.item.text))") {
                $0.mine = false
                $0.owner = SharedOwner.without(AppSettings.userName, $0.owner, people: store.people)
            }
        }
    }

    private func worth(_ w: DayStory.Worth) -> some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if w.kind == "term" { Text("\u{201C}" + w.title.trimmingCharacters(in: CharacterSet(charactersIn: " \u{201C}\u{201D}\"")) + "\u{201D}") } else { Text(store.named(w.title)) }
                }
                .font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text(store.named(w.text)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                if w.kind == "term" { WordButton("I know this one") { withAnimation(.easeOut(duration: 0.2)) { store.knowTerm(w) } }.accessibilityHint("It isn\u{2019}t explained again") }
                else if !w.who.isEmpty, !w.ask.isEmpty { Button("Ask \(Tell.first(w.who)) which is right") { UndoCenter.shared.telling = .question(w.ask, who: w.who, project: nil) }.buttonStyle(SmallButtonStyle(primary: false)).padding(.top, 4) }
            }
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 11)
        }
    }
}
