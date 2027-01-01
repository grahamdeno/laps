import SwiftUI

/// Everything the last export says about a ticket, in rows (0.83).
struct TicketFacts: View {
    let item: JiraItem
    var asOf: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(TicketFact.list(item, now: Date())) { f in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) { name(f).frame(width: 104, alignment: .leading); words(f) }
                    VStack(alignment: .leading, spacing: 2) { name(f); words(f) }
                }
                .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if let asOf { Text("From Jira, \(asOf.formatted(.dateTime.month(.abbreviated).day()))").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.top, 8) }
        }
    }

    private func name(_ f: TicketFact) -> some View { Text(f.name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
    private func words(_ f: TicketFact) -> some View {
        Text(f.words).font(f.warn ? Theme.Pic.text : Theme.Pic.plain).foregroundStyle(f.warn ? Theme.warning : Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// On the page of an action, risk or date: the tickets that go with it, and how each stands. A tap shows the whole ticket.
struct GoesWithTickets: View {
    let thing: ThingRef
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let keys = store.threads.together(with: thing).filter(\.isJira).map(\.id), list = keys.compactMap { store.jira.item($0) }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(list.count == 1 ? "ITS TICKET" : "ITS TICKETS").padding(.bottom, 6)
                ForEach(list) { i in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Button { AskAnywhere.shared.go = .jiraItem(i.key) } label: {
                        HStack(spacing: 12) {
                            KindMark(kind: .ticket, size: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(i.key), \(i.summary)").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                Text(TicketFact.list(i, now: Date()).prefix(3).map(\.words).joined(separator: ". ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).accessibilityHidden(true)
                        }
                        .padding(.vertical, 10).frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Shows the whole ticket")
                }
            }
        }
    }
}

/// What changed about a ticket, and what could (0.83): in the last import, sent in an export, on the user's list to send, and suggested. Nothing when there's none of it.
struct TicketChanges: View {
    let item: JiraItem
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let b = store.jira, mine = b.changes.filter { $0.key == item.key && $0.kind != .create }
        let sent = mine.filter { $0.sentAt != nil }, waiting = mine.filter { $0.sentAt == nil }
        let known = b.importedAt.flatMap { at in store.threads.date(of: .jira(item.key))?.before.last.flatMap { abs($0.until.timeIntervalSince(at)) < 2 ? $0.day : nil } }
        let moved = TicketFact.moved(item.key, in: b.lastDiff, due: item.targetEnd, was: known)
        let ideas = TicketFact.suggested(item.key, in: b)
        if !moved.isEmpty || !mine.isEmpty || !ideas.isEmpty {
            DeskCard(title: "CHANGES") {
                VStack(alignment: .leading, spacing: 18) {
                    if !moved.isEmpty {
                        part("In the last import" + (b.importedAt.map { ", \(day($0))" } ?? "")) {
                            ForEach(moved, id: \.self) { Text($0).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                    if !sent.isEmpty {
                        part("Sent in your export") {
                            ForEach(sent) { c in
                                change(c)
                                Text(TicketFact.sent(c, in: b)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !waiting.isEmpty {
                        part("On your list, not sent yet") {
                            ForEach(waiting) { change($0) }
                            WordButton("Send your list \u{203A}") { push(.jiraSend) }
                        }
                    }
                    if !ideas.isEmpty {
                        part("Suggested") {
                            ForEach(ideas) { f in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(f.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                    let edits = (f.options.first(where: \.best) ?? f.options.first)?.edits.filter { $0.key == item.key && $0.act == "set" } ?? []
                                    ForEach(Array(edits.enumerated()), id: \.offset) { _, e in NowNewView(change: NowNew.edit(e, b) { b.item($0)?.summary }) }
                                }
                            }
                            WordButton("Look at what\u{2019}s suggested \u{203A}") { push(.jiraReview) }
                        }
                    }
                }
            }
        }
    }

    private func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
    private func part<C: View>(_ title: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).accessibilityAddTraits(.isHeader)
            rows()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func change(_ c: JiraChange) -> some View {
        let now: NowNew = c.kind == .link ? NowNew(field: "Link", now: [], new: [c.to]) : NowNew.make(c.field, from: c.from, to: c.to) { store.jira.item($0)?.summary }
        return HStack(alignment: .top) {
            NowNewView(change: now)
            Spacer(minLength: 8)
            Button("Undo") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint(c.sentAt == nil ? "" : "Changes it back here. What you sent stays sent.")
        }
    }
}
