import SwiftUI

// One page for one thing, whatever it's made of (0.71, drawings 76 and 77, approved 2026-12-30): where it stands, when and how that's known, what goes with it, how it got here, and what changes if it's done.

/// "Worked out", "Said", "Set by you" or "From Jira": how a date is known, always in words.
struct HowKnown: View {
    let how: KnownDate.How
    var body: some View {
        Text(how == .workedOut ? "Worked out" : how == .said ? "Said" : how == .jira ? "From Jira" : "Set by you")
            .font(Theme.Pic.label).foregroundStyle(how == .workedOut ? Theme.warning : Theme.link)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).fill(Theme.selected))
            .fixedSize()
    }
}

struct ThingPage: View {
    let thing: ThingRef
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var why = false
    @State private var settling = false
    @Environment(\.showsDetails) private var details

    private var title: String { store.thingName(thing)?.title ?? "This isn\u{2019}t kept any more" }

    var body: some View {
        HStack(spacing: 0) {
            TalkScroll { _ in
                if !details { ThingMove(thing: thing).padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: wide ? .center : .leading) } else {
                VStack(alignment: .leading, spacing: 26) {
                    DetailsHead()
                    head
                    if let q = store.question(thing) { QuestionDetails(text: q.text, page: q.project) }
                    if store.line(thing) != nil { LineDetails(thing: thing) }
                    if store.knownDate(thing)?.day != nil || store.line(thing)?.item.kind == .milestone { when }
                    if !goes.isEmpty { with }
                    if !store.mayGoWith(thing).isEmpty { maybe }
                    if !wide { story; done }
                }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if wide, details {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                ScrollView { VStack(alignment: .leading, spacing: 26) { story; done }.padding(24).frame(maxWidth: .infinity, alignment: .leading) }.frame(width: 356)
            }
        }
        .screenBackground().deskPageTitle("")
        .sheet(isPresented: $why) {
            ScrollView { DateWhy(thing: thing, push: { why = false; push($0) }).padding(20).padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading) }
                .screenBackground().environmentObject(store).presentationDetents([.large]).presentationDragIndicator(.visible).sheetStyle()
        }
        .sheet(isPresented: $settling) {
            SettleThing(thing: thing).environmentObject(store).presentationDetents([.large]).presentationDragIndicator(.visible).sheetStyle()
        }
    }

    private func section<C: View>(_ t: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) { Text(t).font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader); rows() }
    }
    private var chevron: some View { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }

    private var head: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if store.top(thing)?.name == title { EmptyView() } else if wide { BigTitle(title, wide: wide) } else { Text(store.named(title)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
                if let p = store.thingName(thing)?.project {
                    Button { push(.project(p)) } label: { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.link).frame(minHeight: 30).contentShape(Rectangle().inset(by: -7)) }.buttonStyle(.plain).accessibilityHint("Opens the project")
                }
            }
            Text(says).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Who has it, and what it holds up.
    private var says: String {
        let owner = store.thingName(thing)?.owner.map { MeetingBrief.first($0) }, open = store.isOpen(thing)
        var out = [!open ? "Done." : owner.map { "\($0) has it." } ?? "No owner heard yet."]
        let after = store.waiting(for: thing).compactMap { store.thingName($0)?.title }, before = store.waitsOn(thing).compactMap { store.thingName($0)?.title }
        if open, !before.isEmpty { out.append("It waits on \(before.prefix(3).formatted(.list(type: .and))).") }
        if open, !after.isEmpty { out.append("\(after.prefix(3).formatted(.list(type: .and))) \(after.count == 1 ? "waits" : "wait") on it.") }
        return out.joined(separator: " ")
    }

    private var when: some View {
        section("When") {
            let d = store.knownDate(thing)
            Button { why = true } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { dayWords(d); if let d { HowKnown(how: d.how) } }
                            VStack(alignment: .leading, spacing: 4) { dayWords(d); if let d { HowKnown(how: d.how) } }
                        }
                        Text(DateWhy.line(d)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    chevron
                }
                .frame(minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Shows how it\u{2019}s known, and lets you change it")
        }
    }
    private func dayWords(_ d: KnownDate?) -> some View { Text(DateWhy.day(d)).font(Theme.Pic.text).foregroundStyle(Theme.ink) }

    /// What's on its thread, then what waits on it.
    private var goes: [(thing: ThingRef, line: String)] {
        store.threads.together(with: thing).filter { store.thingName($0) != nil }.map { ($0, words($0)) }
            + store.waiting(for: thing).map { w in (w, (store.isOpen(thing) ? "Waits on this." : "Can start now.") + (store.thingName(w)?.owner.map { " " + MeetingBrief.first($0) } ?? "")) }
    }
    private func words(_ r: ThingRef) -> String {
        if r.isJira {
            // Only the user's copy changed: Jira itself has its old status until the list goes in.
            if let c = store.jira.changes.last(where: { $0.kind == .update && $0.key == r.id && $0.field == "Status" }) { return "\(c.to) on your Jira list. \(c.from) in Jira" }
            return store.jira.item(r.id).map { "\($0.status) in Jira" } ?? ""
        }
        if let q = store.question(r) { return q.project.openGaps.contains(q.text) ? "Nobody has answered" : "Answered" }
        if !store.isOpen(r) { return "Done" }
        if store.line(r)?.item.kind == .risk { return "A risk, until this is done" }
        return store.thingName(r)?.owner.map { MeetingBrief.first($0) + " has it" } ?? "No owner heard yet"
    }
    private func open(_ r: ThingRef) {
        if r.isJira { push(.jiraItem(r.id)) } else { push(.thing(r.kind, r.id)) }
    }

    private var with: some View {
        section("Goes with it") {
            ForEach(Array(goes.enumerated()), id: \.element.thing) { n, g in
                Button { open(g.thing) } label: {
                    PicRow(title: store.thingName(g.thing)?.title ?? "", detail: g.line, first: n == 0) { EmptyView() } end: { chevron }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { if store.threads.together(with: thing).contains(g.thing) { Button("Not part of this") { store.takeOff(g.thing) } } }
                .accessibilityAction(named: "Not part of this") { if store.threads.together(with: thing).contains(g.thing) { store.takeOff(g.thing) } }
            }
        }
    }

    /// Asked, one by one; a no is remembered.
    private var maybe: some View {
        section("Part of this?") {
            ForEach(store.mayGoWith(thing), id: \.self) { m in
                VStack(alignment: .leading, spacing: 8) {
                    PicRow(store.thingName(m)?.title ?? "", words(m))
                    FlowButtons {
                        Button("Yes") { store.goesWith(m, thing) }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("No") { store.notWith(m, thing) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            Text("I\u{2019}ll remember for next time.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
    }

    @ViewBuilder private var story: some View {
        if let l = store.line(thing) {
            let all = ThingStory.events(l.item, known: store.threads.date(of: thing))
            section("How it got here") {
                ForEach(all) { e in
                    HStack(alignment: .top, spacing: 14) {
                        Circle().fill(Theme.link).frame(width: 9, height: 9).padding(.top, 7).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) { Text(e.title).font(Theme.Pic.text).foregroundStyle(Theme.ink); if let h = e.how { HowKnown(how: h) } }
                            Text(e.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 3).contentShape(Rectangle()).accessibilityElement(children: .combine)
                    .onTapGesture { if let id = e.meetingID, store.meeting(id) != nil { push(.meeting(id)) } }
                    .accessibilityAddTraits(e.meetingID.flatMap { store.meeting($0) } == nil ? [] : .isButton)
                }
            }
        }
    }

    @ViewBuilder private var done: some View {
        let n = store.ifDone(thing).count
        if store.isOpen(thing), n > 0 {
            section("If it\u{2019}s done") {
                Button { settling = true } label: {
                    PicRow(title: n == 1 ? "1 thing changes" : "\(n) things change", detail: "See \(n == 1 ? "it" : "them") before you say so") { EmptyView() } end: { chevron }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Everything that changes when one thing is done: ticked, approved together, one Undo.
struct SettleThing: View {
    let thing: ThingRef
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var off: Set<String> = []
    @State private var list: [IfDone] = []

    var body: some View {
        let on = list.filter { !off.contains($0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle(store.thingName(thing)?.title ?? "")
                Text(list.count > 1 ? "Done? That settles more than one thing:" : "Done?").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                ForEach(Array(list.enumerated()), id: \.element.id) { n, d in
                    let ticked = !off.contains(d.id)
                    Button { if ticked { off.insert(d.id) } else { off.remove(d.id) } } label: {
                        PicRow(title: title(d), detail: words(d), first: n == 0) { PicBox(done: ticked).opacity(d.what == .frees ? 0 : 1) } end: { EmptyView() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(d.what == .frees).accessibilityAddTraits(ticked && d.what != .frees ? .isSelected : [])
                }
                let n = on.filter { $0.what != .frees }.count
                Button { store.settle(on, label: "\(store.thingName(thing)?.title ?? "It"): done"); dismiss() } label: { Text(n == 1 ? "Approve this one" : "Approve these \(n)").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(n == 0)
                Text("One Undo. Untick anything that isn\u{2019}t so.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .padding(20).padding(.top, 10).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .onAppear { if list.isEmpty { list = store.ifDone(thing) } }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private func title(_ d: IfDone) -> String {
        let n = store.thingName(d.thing)
        return d.what == .frees ? (n?.owner.map { "\(MeetingBrief.first($0)) can start: " } ?? "Can start: ") + (n?.title ?? "") : n?.title ?? ""
    }
    private func words(_ d: IfDone) -> String {
        switch d.what {
        case .ticket: return "Goes on your Jira list as Done"
        case .frees: return "It waited on this"
        case .close:
            if d.thing.kind == "question" { return "Answered" }
            if store.line(d.thing)?.item.kind == .risk { return "This risk is gone" }
            return ["Done", store.thingName(d.thing)?.owner.map { "\(MeetingBrief.first($0)) had it" }].compactMap { $0 }.joined(separator: ". ")
        }
    }
}

/// How a date is known, and what to do about it.
struct DateWhy: View {
    let thing: ThingRef
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var asking: DateAsk?
    @State private var telling: Tell?

    static func day(_ d: KnownDate?) -> String { d?.day.map { (d?.how == .workedOut ? "About " : "") + ThingStory.day($0) } ?? "No date yet" }
    static func line(_ d: KnownDate?) -> String {
        guard let d, d.day != nil else { return "Nobody has given a day" }
        switch d.how {
        case .workedOut: return d.said?.words.map { "From \u{201C}\($0)\u{201D}" } ?? "Nobody named a day"
        case .said: return [d.said?.words.map { "\u{201C}\($0)\u{201D}" }, d.said?.meetingTitle].compactMap { $0 }.joined(separator: " ")
        case .setByUser: return "You set it \(ThingStory.day(d.updatedAt))"
        case .jira: return d.follows.map { "Follows \($0)" } ?? "From your Jira import"
        }
    }

    var body: some View {
        let d = store.knownDate(thing), name = store.thingName(thing)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                BigTitle(Self.day(d))
                Text([name?.title, name?.project].compactMap { $0 }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                if let d, d.day != nil { HowKnown(how: d.how).padding(.top, 4) }
            }
            words(d)
            FlowButtons {
                if let d, d.how == .workedOut, let o = name?.owner, !store.isMe(o) { Button("Ask \(MeetingBrief.first(o)) for a day") { ask(o, name) }.buttonStyle(SmallButtonStyle(primary: true)) }
                Button(d?.how == .jira ? "Set my own date" : "Set the date") { asking = DateAsk(id: UUID(uuidString: thing.id) ?? UUID(), title: name?.title ?? "", date: d?.day ?? Date().addingTimeInterval(7 * 86_400)) }.buttonStyle(SmallButtonStyle(primary: d == nil || d?.how != .workedOut))
                if let k = d?.follows { Button("See \(k)") { push(.jiraItem(k)) }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
            if let id = d?.said?.meetingID, store.meeting(id) != nil {
                Button { push(.meeting(id)) } label: { Text("See it in the meeting").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }
        .sheet(item: $asking) { MilestoneDateSheet(ask: $0, project: name?.project ?? "").environmentObject(store).sheetStyle() }
        .sheet(item: $telling) { t in TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle() }
    }

    private func ask(_ who: String, _ name: (title: String, owner: String?, project: String?)?) {
        let it = Tell.the(name?.title ?? "it")
        telling = Tell(who: who, project: name?.project ?? "", words: "\(MeetingBrief.first(who)), what day do you expect to finish \(it)?", subject: "A day for \(it)")
    }

    private func text(_ t: String) -> some View { Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
    private func quote(_ s: SaidBy) -> some View {
        HStack(spacing: 12) {
            Rectangle().fill(Theme.link).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                if let w = s.words { Text("\u{201C}\(w)\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink) }
                Text([s.who, s.meetingTitle, ThingStory.day(s.at)].compactMap { $0 }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func words(_ d: KnownDate?) -> some View {
        if let d, let day = d.day {
            switch d.how {
            case .workedOut:
                text("Nobody said \(ThingStory.day(day)). I worked it out from this:")
                if let s = d.said { quote(s) }
                text("A real day is better: ask for one, or set it.")
            case .said:
                if let s = d.said { quote(s) }
            case .setByUser: text("You set it \(ThingStory.day(d.updatedAt)). An import never moves it.")
            case .jira: text((d.follows.map { "This date follows ticket \($0)." } ?? "This date came from Jira.") + " When it changes in Jira, it changes here at your next import.")
            }
        } else { text("Nobody has given a day for this.") }
    }
}
