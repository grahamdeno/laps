import SwiftUI

/// A Jira ticket in the user's own order (0.83, drawings 110 to 112): its type and key at the top, the Summary, what's checked most, Description and Acceptance Criteria on the first screen, then what changed and the rest.
/// The names are Jira's.
struct TicketPage: View {
    let item: JiraItem
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("ticketChanges") private var showing = false
    @State private var whole = false
    @State private var mail: OutgoingMail?
    @State private var sending: Set<UUID> = []
    @State private var notice: String?
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    private var two: Bool { width >= 620 && typeSize < .accessibility1 }
    private var book: JiraBook { store.jira }
    private var mine: [JiraChange] { book.changes.filter { $0.key == item.key && $0.kind != .create } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.named(item.summary)).font(two ? Theme.Pic.big : Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
            if item.proposed {
                Text("Proposed. Not in Jira yet.").font(Theme.Pic.subStrong).foregroundStyle(Theme.accentText)
                if let c = book.changes.first(where: { $0.kind == .create && $0.key == item.key }) { Button("Take back this proposal") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
            first
            if two {
                HStack(alignment: .top, spacing: 32) {
                    VStack(alignment: .leading, spacing: 14) { texts; ideas }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) { changes; rest }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else { texts; ideas; VStack(alignment: .leading, spacing: 0) { changes; rest } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .mailing($mail, notice: { notice = $0 }, outcome: { said in
            notice = said == "Not sent" ? nil : said + "."
            if ["Sent", "Opened in Mail"].contains(said) { store.markJiraSent(Date(), only: sending) }
        })
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    // MARK: What's checked most

    private var first: some View {
        let top = TicketFact.top(item, now: Date())
        return VStack(alignment: .leading, spacing: 0) {
            hair
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .topLeading), count: typeSize >= .accessibility1 ? 1 : two ? max(4, top.count) : 2), alignment: .leading, spacing: 10) {
                ForEach(top) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        if f.name == "Status" {
                            Text(f.words.uppercased()).font(Theme.Pic.label).foregroundStyle(Theme.link).padding(.horizontal, 7).padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).strokeBorder(Theme.link, lineWidth: 1.5))
                        } else { Text(f.words).font(f.warn ? Theme.Pic.text : Theme.Pic.plain).foregroundStyle(f.warn ? Theme.warning : Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 11)
            hair
            ForEach(Array(item.links.filter { TicketFact.holds($0) }.enumerated()), id: \.offset) { _, l in link(l); hair }
        }
    }

    private func link(_ l: JiraLink) -> some View {
        Button { push(.jiraItem(l.key)) } label: {
            (Text(l.relation.prefix(1).uppercased() + l.relation.dropFirst() + "  ").foregroundColor(Theme.inkSecondary) + Text(l.key).fontWeight(.semibold).foregroundColor(Theme.link) + Text(book.item(l.key).map { " \($0.summary)" } ?? "").foregroundColor(Theme.ink))
                .font(Theme.Pic.plain).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Its words

    private var texts: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                let long = item.description.count > 130 || item.description.contains("\n")
                HStack(alignment: .firstTextBaseline) {
                    heading("Description")
                    Spacer(minLength: 8)
                    if long, !two { Button(whole ? "Less" : "More") { withAnimation(.easeOut(duration: 0.2)) { whole.toggle() } }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).padding(8).contentShape(Rectangle()).padding(-8).accessibilityLabel(whole ? "Less of the description" : "More of the description") }
                }
                if item.description.isEmpty { Text("None").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }
                else if whole || two || !long { ReadingText(item.description) }
                else { Text(item.description).font(Theme.Pic.plain).foregroundStyle(Theme.ink).lineLimit(3) }
            }
            if item.isWork || !item.acceptance.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    heading("Acceptance Criteria")
                    if item.acceptance.isEmpty { Text("None yet").font(Theme.Pic.text).foregroundStyle(Theme.warning) }
                    ForEach(Array(item.acceptanceLines.enumerated()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "square").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true); Text(l).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    }
                    if item.acceptanceReadsAsTasks { Text("These read as tasks. Acceptance criteria usually say what is true when it\u{2019}s done.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
    }
    private func heading(_ t: String) -> some View { Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }

    /// What Jonas would change, with why, and one tap to put it on the list.
    @ViewBuilder private var ideas: some View {
        ForEach(TicketFact.suggested(item.key, in: book).prefix(2)) { f in
            VStack(alignment: .leading, spacing: 10) {
                hair
                Text(store.named(f.title)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                FlowButtons {
                    if let o = f.options.first(where: \.best), !o.label.isEmpty { Button(o.label) { store.useFix(f, o) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint("Goes on your list. Nothing changes in Jira.") }
                    Button("Look at it") { push(.jiraReview) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }

    // MARK: What changed

    @ViewBuilder private var changes: some View {
        let known = book.importedAt.flatMap { at in store.threads.date(of: .jira(item.key))?.before.last.flatMap { abs($0.until.timeIntervalSince(at)) < 2 ? $0.day : nil } }
        let moved = TicketFact.moved(item.key, in: book.lastDiff, due: item.targetEnd, was: known), n = moved.count + mine.count
        hair
        Toggle(isOn: $showing.animation(.easeOut(duration: 0.2))) {
            (Text("Show changes").foregroundColor(Theme.ink) + Text(n == 0 ? "" : "  \(n)").foregroundColor(Theme.inkSecondary)).font(Theme.Pic.text)
        }
        .tint(Theme.switchOn).padding(.vertical, 7).accessibilityValue(showing ? "On" : "Off")
        if showing {
            if n == 0 { Text("Nothing has changed.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(.bottom, 12) }
            ForEach(moved, id: \.self) { m in
                hair
                VStack(alignment: .leading, spacing: 2) {
                    Text(m).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text("In the last import" + (book.importedAt.map { ", \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .fixedSize(horizontal: false, vertical: true).padding(.vertical, 10)
            }
            ForEach(mine) { c in
                hair
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        change(c)
                        Text(c.sentAt == nil ? "On your list, not sent" : TicketFact.sent(c, in: book)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint(c.sentAt == nil ? "" : "Changes it back here. What you sent stays sent.")
                }
                .padding(.vertical, 10)
            }
            if !mine.isEmpty { Button("Email me these") { email() }.buttonStyle(SmallButtonStyle(primary: true)).padding(.vertical, 12) }
            if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.bottom, 10) }
        }
    }

    private func change(_ c: JiraChange) -> some View {
        let w: NowNew = c.kind == .link ? NowNew(field: "Link", now: [], new: [c.to]) : NowNew.make(c.field, from: c.from, to: c.to) { book.item($0)?.summary }
        return NowNewView(change: NowNew(field: c.kind == .link ? "Issue Links" : c.field, now: w.now, new: w.new))
    }

    private func email() {
        sending = Set(mine.map(\.id))
        let title: (String) -> String? = { book.item($0)?.summary }
        mail = OutgoingMail(to: AppSettings.workEmail.isEmpty ? [] : [AppSettings.workEmail], subject: TicketMail.subject(item.key, mine), body: TicketMail.plain(mine, title: title), html: TicketMail.html(mine, title: title))
    }

    // MARK: The rest

    private var rest: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let p = item.parent, let e = book.item(p) { hair; row(item.isEpic ? "Parent Link" : "Epic Link") { Button { push(.jiraItem(p)) } label: { Text(e.summary).font(Theme.Pic.text).foregroundStyle(Theme.link).multilineTextAlignment(.leading).contentShape(Rectangle()) }.buttonStyle(.plain) } }
            ForEach(TicketFact.rest(item)) { f in hair; row(f.name) { Text(f.words).font(Theme.Pic.plain).foregroundStyle(Theme.ink) } }
            ForEach(Array(item.links.filter { !TicketFact.holds($0) }.enumerated()), id: \.offset) { _, l in hair; link(l) }
            hair
            if let at = book.importedAt, !item.proposed { Text("From Jira, \(at.formatted(.dateTime.month(.wide).day()))").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.top, 9) }
        }
    }
    private func row<C: View>(_ name: String, @ViewBuilder _ words: () -> C) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { Text(name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(width: 108, alignment: .leading); words().frame(maxWidth: .infinity, alignment: .leading) }
            VStack(alignment: .leading, spacing: 2) { Text(name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary); words() }
        }
        .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// On the page of an action: the tickets that go with it, and how each stands. A tap shows the whole ticket.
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
                            Image(systemName: JiraIcon.symbol(i.type)).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 24).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(i.type) \(i.key), \(i.summary)").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                Text(TicketFact.top(i, now: Date()).prefix(3).map(\.words).joined(separator: ". ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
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
