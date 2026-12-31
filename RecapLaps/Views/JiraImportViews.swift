import SwiftUI

// "Your Jira import" (0.70, drawings 77 and 78, approved 2026-12-30): what moved, what waits on it, what can close, what isn't done after all, and what only the user can say.

extension ImportNews {
    static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }
    /// Why it's here, in a few words.
    var line: String {
        switch what {
        case .moved(_, let to): return "Now \(Self.day(to))"
        case .differs(let mine, let jira): return "You set \(Self.day(mine)). Jira says \(Self.day(jira))"
        case .dateGone(let was): return "Jira has no date now. It was \(Self.day(was))"
        case .finishedThere: return "\(ticket) is done in Jira"
        case .openThere: return "Done here. \(ticket) is still open in Jira"
        case .missing: return "\(ticket) isn\u{2019}t in this export"
        case .afterParent(let p, let mine, let above): return "Due \(Self.day(mine)). \(p), which it\u{2019}s part of, is due \(Self.day(above))"
        case .landed: return "It\u{2019}s in Jira now"
        case .notThere(let o): return "You marked it done. Jira still says \(o.was.isEmpty ? "nothing" : o.was)"
        }
    }
}

/// The way in, on Work's Jira page.
struct ImportRow: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        let moved = store.movedByImport.count, asks = store.importNews.count
        Button { push(.jiraImport) } label: {
            PicRow(title: "Your Jira import", detail: [moved == 0 ? nil : moved == 1 ? "1 date moved" : "\(moved) dates moved", asks == 0 ? nil : asks == 1 ? "1 thing to decide" : "\(asks) things to decide"].compactMap { $0 }.joined(separator: ", ")) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct JiraImportPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var undo = UndoCenter.shared
    @State private var off: Set<String> = []
    @State private var open: ImportNews?

    private var ticks: [ImportNews] { store.importNews.filter { n in if case .notThere = n.what { return true }; return store.canClose(n) } }
    private var closing: [ImportNews] { ticks.filter { if case .finishedThere = $0.what { return true }; return false } }
    private var back: [ImportNews] { ticks.filter { if case .notThere = $0.what { return true }; return false } }
    private var asks: [ImportNews] { let t = Set(ticks.map(\.id)); return store.importNews.filter { !t.contains($0.id) } }
    private var imported: UndoCenter.Entry? { undo.recent.first { $0.label.hasPrefix("Imported ") } }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    head
                    if !store.movedByImport.isEmpty { moved }
                    if !store.waitsOnMoved.isEmpty { waits }
                    if !ticks.isEmpty { settle }
                    if !asks.isEmpty { decide }
                }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if wide, let n = open ?? asks.first {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                ScrollView { ImportQuestion(news: n, push: push) { open = nil }.padding(24).frame(maxWidth: .infinity, alignment: .leading) }.frame(width: 356).id(n.id)
            }
        }
        .screenBackground().deskPageTitle("Your Jira import")
        .sheet(item: Binding(get: { wide ? nil : open }, set: { open = $0 })) { n in
            ScrollView { ImportQuestion(news: n, push: { r in open = nil; push(r) }) { open = nil }.padding(20).padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading) }
                .screenBackground().environmentObject(store).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).sheetStyle()
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle("Your Jira import", wide: wide)
                    if let at = store.jira.importedAt { Text(at.formatted(.dateTime.weekday(.wide).hour().minute())).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                Spacer(minLength: 8)
                if let e = imported { Button("Undo") { undo.undo(e.id) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint("Takes back the whole import") }
            }
            Text(says).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var says: String {
        let m = store.movedByImport, places = Set(m.map(\.project)).sorted()
        var out: [String] = []
        if !m.isEmpty { out.append((m.count == 1 ? "1 date moved." : "\(m.count) dates moved.") + " I updated \(m.count == 1 ? "it" : "them") on \(places.formatted(.list(type: .and))), so your reports match Jira.") }
        if !closing.isEmpty { out.append(closing.count == 1 ? "1 thing is finished." : "\(closing.count) things are finished.") }
        if !back.isEmpty { out.append(back.count == 1 ? "1 isn\u{2019}t done after all." : "\(back.count) aren\u{2019}t done after all.") }
        return out.isEmpty ? (asks.isEmpty ? "Nothing here changed." : "No dates moved.") : out.joined(separator: " ")
    }

    private func section<C: View>(_ title: String, _ n: Int, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack { Text(title).font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader); Spacer(); if n > 0 { Text("\(n)").font(Theme.Pic.button).foregroundStyle(Theme.link) } }
            rows()
        }
    }

    private var moved: some View {
        section("Moved", store.movedByImport.count) {
            ForEach(Array(store.movedByImport.enumerated()), id: \.element.id) { n, m in
                Button { push(.thing(m.thing.kind, m.thing.id)) } label: {
                    PicRow(title: m.title, detail: (m.from.map { ImportNews.day($0) + " \u{2192} " } ?? "") + ImportNews.day(m.to), first: n == 0) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens it, with everything that goes with it")
            }
        }
    }

    private var waits: some View {
        section("Waits on one of these", 0) {
            ForEach(Array(store.waitsOnMoved.enumerated()), id: \.offset) { n, w in
                if let t = store.thingName(w.thing) {
                    let mine = store.threads.date(of: w.thing)?.day
                    Button { push(w.thing.isJira ? .jiraItem(w.thing.id) : .thing(w.thing.kind, w.thing.id)) } label: { PicRow(title: t.title, detail: [t.owner.map { MeetingBrief.first($0) + " has it" + (mine.map { " for " + ImportNews.day($0) } ?? "") }, "\(w.on.title) is now \(ImportNews.day(w.on.to))"].compactMap { $0 }.joined(separator: ". "), first: n == 0) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
        }
    }

    private var settle: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !closing.isEmpty { section("Can close", closing.count) { list(closing) } }
            if !back.isEmpty { section("Not done after all", back.count) { list(back) } }
            let on = ticks.filter { !off.contains($0.id) }
            Button { store.approveImport(on) } label: { Text(on.count == 1 ? "Approve this one" : "Approve these \(on.count)").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }
                .buttonStyle(PrimaryButtonStyle()).disabled(on.isEmpty)
            Text(ticks.count == 1 ? "Untick it if it isn\u{2019}t so." : "One Undo for all of them. Untick anything that isn\u{2019}t so.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func list(_ all: [ImportNews]) -> some View {
        ForEach(Array(all.enumerated()), id: \.element.id) { n, r in
            let on = !off.contains(r.id), t = store.thingName(r.thing)
            Button { if on { off.insert(r.id) } else { off.remove(r.id) } } label: {
                PicRow(title: t?.title ?? r.ticket, detail: [r.line, t?.owner.map { MeetingBrief.first($0) + " had it" }].compactMap { $0 }.joined(separator: ". "), first: n == 0) { PicBox(done: on) } end: { EmptyView() }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(on ? "Unticks it" : "Ticks it")
        }
    }

    private var decide: some View {
        section("You decide", asks.count) {
            ForEach(Array(asks.enumerated()), id: \.element.id) { n, r in
                Button { open = r } label: {
                    PicRow(title: store.thingName(r.thing)?.title ?? r.ticket, detail: r.line, first: n == 0) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// One thing only the user can say.
struct ImportQuestion: View {
    let news: ImportNews
    let push: (DeskRoute) -> Void
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var asking: DateAsk?

    private var name: (title: String, owner: String?, project: String?)? { store.thingName(news.thing) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BigTitle(name?.title ?? news.ticket)
            if let p = name?.project { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            words
            buttons
            Button { push(.jiraItem(news.ticket)) } label: { Text("See \(news.ticket)").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).opacity(store.jira.item(news.ticket) == nil ? 0 : 1).disabled(store.jira.item(news.ticket) == nil)
        }
        .sheet(item: $asking) { a in MilestoneDateSheet(ask: a, project: name?.project ?? "").environmentObject(store).sheetStyle() }
    }

    private func text(_ t: String) -> some View { Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private var words: some View {
        switch news.what {
        case .differs(let mine, let jira):
            VStack(spacing: 9) {
                PicRow(ImportNews.day(mine), store.threads.date(of: news.thing).map { "You set it \(ImportNews.day($0.updatedAt))" } ?? "You set it")
                PicRow(ImportNews.day(jira), "Jira, ticket \(news.ticket)", first: false)
            }
            text("Your date stays until you say otherwise.")
        case .finishedThere: text("\(news.ticket) is done in Jira, but this may be only part of it. Is it finished?")
        case .openThere: text("You finished this, and \(news.ticket) is still open in Jira. Which is right?")
        case .missing: text("\(news.ticket) isn\u{2019}t in this export. It may have been deleted, or left out. I haven\u{2019}t counted it as finished.")
        case .dateGone(let was): text("Jira doesn\u{2019}t give a date any more. Does \(ImportNews.day(was)) still hold?")
        default: text(news.line + ".")
        }
    }

    @ViewBuilder private var buttons: some View {
        switch news.what {
        case .differs(let mine, _):
            Button { store.keepMyDate(news); done() } label: { Text("Keep \(ImportNews.day(mine))").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            FlowButtons {
                Button("Follow Jira") { store.takeJiraDate(news); done() }.buttonStyle(SmallButtonStyle(primary: false))
                another(mine)
            }
            small("Keep yours, and Jira needs changing. I\u{2019}ll add it to your list.")
        case .finishedThere:
            FlowButtons {
                Button("Close it") { store.close(news.thing, true); done() }.buttonStyle(SmallButtonStyle(primary: true))
                Button("Keep it open") { store.leaveImport(news); done() }.buttonStyle(SmallButtonStyle(primary: false))
            }
        case .openThere:
            FlowButtons {
                Button("It\u{2019}s done") { try? store.jiraUpdate(news.ticket, ["Status": "Done"], why: "Finished here"); done() }.buttonStyle(SmallButtonStyle(primary: true))
                Button("Open it again") { store.close(news.thing, false); done() }.buttonStyle(SmallButtonStyle(primary: false))
            }
            small("If it\u{2019}s done, closing \(news.ticket) goes on your list of changes for Jira.")
        case .dateGone(let was):
            FlowButtons {
                Button("Keep \(ImportNews.day(was))") { keep(was) }.buttonStyle(SmallButtonStyle(primary: true))
                another(was)
            }
        default:
            FlowButtons { Button("Leave it") { store.leaveImport(news); done() }.buttonStyle(SmallButtonStyle(primary: false)) }
        }
    }

    private func keep(_ d: Date) {
        if let id = UUID(uuidString: news.thing.id), let p = name?.project { store.setMilestoneDate(id, d, in: p) }
        done()
    }

    @ViewBuilder private func another(_ d: Date) -> some View {
        if news.thing.kind == "line", let id = UUID(uuidString: news.thing.id) {
            Button("Another date") { asking = DateAsk(id: id, title: name?.title ?? "", date: d) }.buttonStyle(SmallButtonStyle(primary: false))
        }
    }
}
