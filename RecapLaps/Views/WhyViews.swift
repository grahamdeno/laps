import SwiftUI

/// Why a question is worth asking (0.36): where it came from, in the words that were said, and what depends on it.
struct WhyCard: View {
    let q: OpenQuestion
    var explain: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @State private var why: WhyAsk?
    @State private var reading: WhyAsk.Said?

    var body: some View {
        DeskCard(title: "WHY ASK") {
            if let why {
                if let r = why.reason { Text(r).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                if let s = why.said {
                    Button { reading = s } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Came up in \(s.title), \(ShelfView.day(s.date))").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            if let w = s.words { Text("\u{201C}\(w)\u{201D}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens what was said around it")
                }
                ForEach(why.ties) { t in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.words).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(t.detail).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
                }
                if why.reason == nil, why.said == nil, why.ties.isEmpty {
                    Text("The AI raised it from a summary. No meeting has these words, and no date or risk is tied to it, so it may not matter much.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
            if let explain { Button("Explain it to me", action: explain).buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Asks the AI for the background") }
        }
        .task(id: q.id) {
            let pages = q.projects.compactMap { store.project(named: $0) }, own = q.meetingID
            let near = store.keptMeetings.filter { m in m.id == own || q.projects.contains { p in MeetingFocus.isAbout(m, project: p) } }
            let question = q
            let found = await Task.detached { WhyAsk.work(question, pages: pages, meetings: near) }.value
            if !Task.isCancelled { why = found }
        }
        .sheet(item: $reading) { s in WhatWasSaid(said: s, heard: q.text).environmentObject(store).sheetStyle() }
    }
}

extension WhyAsk.Said: Identifiable { var id: UUID { meetingID } }

/// The part of the meeting it came from.
private struct WhatWasSaid: View {
    let said: WhyAsk.Said
    let heard: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let m = store.meeting(said.meetingID)
        let lines = m.map { HeardContext.window($0, heard: heard, before: 8, after: 8).lines } ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(lines) { l in
                        Text(l.text).font(l.isHeard ? Theme.body.weight(.semibold) : Theme.body).foregroundStyle(l.isHeard ? Theme.ink : Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if lines.isEmpty, let s = m?.summary { Text(BriefCard.markdown(s)).font(Theme.body).foregroundStyle(Theme.ink) }
                }
                .textSelection(.enabled).padding(20).frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle("\(said.title), \(ShelfView.day(said.date))").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Why, over a meeting's page.
struct WhySheet: View {
    let q: OpenQuestion
    let explain: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(q.text).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    WhyCard(q: q) { dismiss(); explain() }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle("").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
