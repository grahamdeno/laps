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

/// What changed about a ticket (0.83): in the last import, and here, waiting to go into Jira. Nothing when neither did.
struct TicketChanges: View {
    let item: JiraItem
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let b = store.jira, mine = b.changes.filter { $0.key == item.key && $0.kind != .create }
        let known = b.importedAt.flatMap { at in store.threads.date(of: .jira(item.key))?.before.last.flatMap { abs($0.until.timeIntervalSince(at)) < 2 ? $0.day : nil } }
        let moved = TicketFact.moved(item.key, in: b.lastDiff, due: item.targetEnd, was: known)
        if !moved.isEmpty || !mine.isEmpty {
            DeskCard(title: "WHAT CHANGED") {
                if !moved.isEmpty {
                    Text("In Jira" + (b.importedAt.map { ", by \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    ForEach(moved, id: \.self) { Text($0).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                }
                if !mine.isEmpty {
                    if !moved.isEmpty { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4) }
                    Text("By you, not in Jira yet").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    ForEach(mine) { c in
                        HStack(alignment: .top) {
                            NowNewView(change: c.kind == .link ? NowNew(field: "Link", now: [], new: [c.to]) : NowNew.make(c.field, from: c.from, to: c.to) { b.item($0)?.summary })
                            Spacer(minLength: 8)
                            Button("Undo") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        }
                    }
                    WordButton("Send your changes \u{203A}") { push(.jiraSend) }
                }
            }
        }
    }
}
