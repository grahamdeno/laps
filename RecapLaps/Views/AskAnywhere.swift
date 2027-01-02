import SwiftUI

// Ask from anywhere (0.27, approved 2026-12-26): one button on every page. The conversation opens over the lower half on iPhone and beside the
// page on iPad and Mac, knows what's on screen, and can be put down and picked up again.

/// What a conversation is about, taken from the page it was started on.
struct AskAbout: Equatable {
    var scope: DiscussionScope = .all
    /// Said on the chip. Empty: everything.
    var title = ""
    /// For the AI, when the page is about something smaller than its scope: "the milestone \u{201C}Cutover\u{201D}".
    var viewing: String?

    var isEverything: Bool { title.isEmpty }
    /// What a question asked here is kept as being about (0.75). Nil on Today and the lists, which aren't about one thing.
    var subject: OneTalk.Subject? {
        if let thing { return thing }
        if let place { return .init(key: "page:" + place.lowercased(), title: place) }
        if case .project(let p) = scope { return .init(key: "project:" + MeetingLibrary.key(p), title: p) }
        return isEverything || screen != nil || tells || explains ? nil : .init(key: scope == .all ? "title:" + title.lowercased() : scope.raw, title: title)
    }
    @MainActor static func scoped(_ s: DiscussionScope, _ store: MeetingStore) -> AskAbout { s == .all ? AskAbout() : AskAbout(scope: s, title: s.words(store.keptMeetings)) }
    /// What the bar says on this page.
    /// A person goes by their first name in the field.
    var short: String? = nil
    /// My work (0.32): the bar opens the questions there instead of a conversation.
    var explains = false
    /// The page that says what's on it (0.37).
    var screen: String? = nil
    /// The Meetings page (0.55): the bar finds a meeting there first.
    var meetings = false
    /// Today, with one thing on top (0.62): what's said here is about that.
    var tells = false
    /// Its own words in the bar (0.63).
    var says: String? = nil
    /// The page's own conversation goes by this name (0.82): "Reports".
    var place: String? = nil
    /// What the top of the page says it is (0.83). Nil where the page is a place or a list.
    var top: PageTop? = nil
    /// The one thing the page is about, which has a conversation of its own (0.83).
    var thing: OneTalk.Subject? = nil
    var field: String { tells ? "Tell me what\u{2019}s different" : says ?? (meetings ? "Ask about any meeting" : explains ? "Change it by talking" : isEverything ? "Ask or find" : "Ask about \(short ?? title)") }

    /// The page a route opens. Nil: a page with a conversation, or a bar of its own where the button would be, so it isn't shown.
    @MainActor static func page(_ r: DeskRoute, _ store: MeetingStore) -> AskAbout? {
        func project(_ n: String, _ viewing: String? = nil) -> AskAbout {
            let name = store.project(named: n)?.name ?? n
            return name.isEmpty ? AskAbout() : AskAbout(scope: .project(name), title: name, viewing: viewing)
        }
        switch r {
        case .discussion, .newDiscussion, .thread, .askAbout, .changeRisks, .find, .update, .settle, .discussions, .usage: return nil
        case .details(let r): return page(r, store)
        case .make(let k, let p): return k == .practice ? nil : project(p)
        case .jobStart(_, let p): return project(p)
        case .project(let n), .status(let n), .jiraProject(let n):
            var a = project(n)
            if case .project = r, !a.isEverything { a.top = PageTop(kind: .project, name: a.title) }
            return a
        case .projectGroup(let n, let g): return project(n, store.projectMap(n)?.groups.first { $0.id == g }.map { "the part of it called \u{201C}\($0.name)\u{201D}: \($0.line)" })
        case .productArea(let p, let a):
            let team = store.knowHow.areas.first { $0.id == a }?.name
            return project(p, team.map { "the \($0) team's part of it" })
        case .meeting(let id):
            guard let m = store.meeting(id) else { return AskAbout() }
            return AskAbout(scope: .meeting(id), title: m.title, top: PageTop(kind: m.given.map { ThingKind($0.kind) } ?? .meeting, name: m.title, project: MeetingLibrary.projects(of: m).first ?? ""))
        case .sheet(let id):
            guard let a = store.openAction(id) else { return AskAbout() }
            let p = store.sheet(id)?.project ?? ""
            return AskAbout(scope: p.isEmpty ? .meeting(a.meeting.id) : .project(p), title: p.isEmpty ? a.meeting.title : p, viewing: "the action \u{201C}\(a.item.text)\u{201D}. " + (store.sheet(id)?.text(names: TeamName.owner) ?? "").replacingOccurrences(of: "\n", with: " "), short: "this")
        case .askPerson(let n): return AskAbout(title: GoesBy.shown(n), viewing: "everything to ask \(TeamName.owner(n))", short: MeetingBrief.first(n))
        case .matter(let id):
            guard let m = store.matter(id) else { return AskAbout() }
            return AskAbout(scope: m.project.isEmpty ? .all : .project(m.project), title: m.project.isEmpty ? m.title : m.project, viewing: "\u{201C}\(m.title)\u{201D}: \(m.line)", top: m.lead?.thing.flatMap { store.top($0) }, thing: m.lead?.thing.flatMap { store.subject($0) })
        case .ready(let id):
            let m = CalendarReminders.shared.todaysMeetings().first { MeetingBrief.id($0.title, $0.start) == id }
            return m.map { AskAbout(title: $0.title, viewing: "the meeting \u{201C}\($0.title)\u{201D}, coming up today") } ?? AskAbout()
        case .person(let n): return AskAbout(title: GoesBy.shown(n), viewing: "the page about \(TeamName.owner(n)): their work and what they were asked for. The reader may be telling what they said: propose the changes", short: MeetingBrief.first(n), says: "Tell me what \(MeetingBrief.first(n)) said", top: PageTop(kind: .person, name: GoesBy.shown(n), person: n))
        case .area(let id):
            guard let a = store.knowHow.areas.first(where: { $0.id == id }) else { return AskAbout() }
            return AskAbout(title: a.name, viewing: "the page about the \(a.name) team", top: PageTop(kind: .team, name: a.name))
        case .jiraItem(let k): return thing(.jira(k), store)
        case .thing(let k, let id): return thing(ThingRef(kind: k, id: id), store)
        case .people, .everyone: return people
        case .work: return work(UserDefaults.standard.object(forKey: "workFront") as? Bool ?? true ? "" : UserDefaults.standard.string(forKey: "workPart") ?? "")
        case .meetings, .given: return AskAbout(meetings: true)
        case .recipe: return nil
        case .filed(let id): return store.work.filed.first { $0.id == id }.map { AskAbout(title: $0.title, viewing: "the report \u{201C}\($0.title)\u{201D}: \(String($0.text.prefix(4000)))", top: PageTop(kind: .report, name: $0.title)) } ?? AskAbout()
        case .myWork: return AskAbout(title: "My work", viewing: "the drawing of the reader's organization, teams and projects", explains: true)
        case .decisions(let k, let n):
            let what = "the decision log of \u{201C}\(n)\u{201D}"
            return k == MeetingLibrary.Kind.projects.rawValue ? project(n, what) : AskAbout(title: n, viewing: what)
        case .shelf(let k, let n):
            return k == MeetingLibrary.Kind.projects.rawValue ? project(n) : AskAbout(title: n, viewing: "the page for the meeting \u{201C}\(n)\u{201D}, every time it was held: what's still open and what was decided")
        case .map(let id):
            guard let m = store.mapBook.maps.first(where: { $0.id == id }) else { return AskAbout() }
            return AskAbout(title: m.title, viewing: "the map \u{201C}\(m.title)\u{201D}")
        case .whyPush: return store.pushing().matter.map { AskAbout(scope: .project($0.project), title: $0.project, viewing: "why \u{201C}\($0.title)\u{201D} is what to push: \($0.line)") } ?? AskAbout()
        default: return AskAbout()
        }
    }

    /// One thing's own page.
    @MainActor static func thing(_ r: ThingRef, _ store: MeetingStore) -> AskAbout {
        guard let t = store.top(r) else { return AskAbout() }
        return AskAbout(scope: t.project.isEmpty ? .all : .project(t.project), title: t.name, viewing: store.thingWords(r), short: "this", says: "Ask or tell me about this", top: t, thing: store.subject(r))
    }

    /// Today: about the one thing on top, else about everything.
    @MainActor static func today(_ store: MeetingStore) -> AskAbout {
        AskAbout(title: "Today", viewing: "today's page. What the reader says there is most likely about the one thing on top, and may be what's different about it: propose the changes. When they say they did, sent or filed something in their hands, or can't, propose handed for it. When they say why something wasn't done, help with what has to change and write it again when its words should change" + store.handedText(ids: true), screen: "today", says: store.liveMatters().isEmpty ? "Ask me anything" : "Reply, or ask me anything")
    }

    /// The first page of a place (0.77).
    @MainActor static func place(_ p: Place, _ store: MeetingStore) -> AskAbout {
        switch p {
        case .today: return today(store)
        case .projects: return AskAbout(viewing: "the page with every project: how each is doing, what's on the reader and the next date. A question may be about what runs across them, or what happens if something slips", says: "Ask about your projects", place: "Projects")
        case .reports: return AskAbout(viewing: "the Reports page: the reports that come to the reader and the filing cabinet of meetings and old reports", says: "Ask about a report", place: "Reports")
        }
    }

    /// The lists in Work: a question there is about what's on screen, by its number too (0.37).
    static func work(_ part: String) -> AskAbout {
        switch part {
        case "Actions": return AskAbout(title: "your actions", viewing: "the reader's list of open actions", screen: "actions")
        case "Questions": return AskAbout(title: "your questions", viewing: "the reader's list of questions still to ask", screen: "questions")
        case "Risks": return AskAbout(title: "your risks", viewing: "the reader's board of open risks", screen: "risks")
        case "": return AskAbout(title: "Work", viewing: "the reader's Work page: their own next actions, what others owe and what nobody has. The reader may be telling what's different: propose the changes", tells: true)
        default: return AskAbout()
        }
    }

    static var people: AskAbout { AskAbout(viewing: "the People page: who owes what to whom", says: "Ask about anyone", place: "People") }

    static func isFull(_ r: DeskRoute) -> Bool {
        switch r { case .share, .jiraReview, .jiraSend, .settle: return true; default: return false }
    }

    /// Where words selected on it were read.
    @MainActor func source(_ store: MeetingStore) -> String? {
        if case .meeting(let id) = scope, let m = store.meeting(id) { return "\(m.title), \(m.startedAt.formatted(.dateTime.month(.abbreviated).day()))" }
        return title.isEmpty ? nil : title
    }

    static func milestone(_ title: String, on project: String) -> AskAbout {
        AskAbout(scope: .project(project), title: title, viewing: "the milestone \u{201C}\(title)\u{201D} on \(project)")
    }
}

/// The one conversation that follows the user from page to page.
@MainActor
final class AskAnywhere: ObservableObject {
    static let shared = AskAnywhere()

    struct Talk: Equatable {
        var about: AskAbout
        var discussion: Discussion
        static func == (a: Talk, b: Talk) -> Bool { a.discussion.id == b.discussion.id && a.about == b.about }
    }

    /// A page to open in place of the conversation (0.33).
    @Published var go: DeskRoute?
    @Published private(set) var talk: Talk?
    @Published var open = false
    /// A project's page opened it (0.75): it goes away with the projects, not left beside another place.
    var openedItself = false
    func leftProjects(_ store: MeetingStore) { if openedItself, open { putDown(store) }; openedItself = false }
    /// Looking for a meeting, on the Meetings page (0.55).
    @Published var finding = false
    /// The page on screen. Nil: it has no button.
    @Published private(set) var here: AskAbout?
    /// Words selected on a page, for the next question (0.28).
    @Published var quote: AskQuote?
    /// A question to ask as soon as it opens (0.31: "Why?" on a project).
    @Published var ready: String?
    /// It was said out loud on a page, so the answer is too (0.37).
    private(set) var readySpoken = false
    /// What's on the page right now, in words, for a question about it (0.37). Set by the page; sent only with a question asked there.
    private var screen: (page: String, words: String)?
    func shows(_ page: String, _ words: String) { screen = (page, words) }
    func left(_ page: String) { if screen?.page == page { screen = nil } }
    /// With what's on screen when the page says it. Nil: about everything.
    func viewing(_ about: AskAbout?) -> String? {
        guard let v = about?.viewing else { return nil }
        guard let page = about?.screen, let s = screen, s.page == page else { return v }
        return v + "\n" + s.words
    }
    /// Opened by holding the button: it listens at once.
    private(set) var listening = false
    /// Something to pick for the message as soon as the conversation is open (0.78).
    enum Attach: Equatable { case paste, pick(AddKind) }
    @Published var attach: Attach?
    func attaching(_ k: AddKind?, _ store: MeetingStore, about: AskAbout?) {
        start(store, about: about)
        attach = k.map { .pick($0) } ?? .paste
    }

    /// The page on screen is a conversation itself (Today since 0.65, the others on iPhone since 0.82): what's asked is asked there, not in a sheet. Which one, since a page
    /// that's coming is there before the one it covers has gone.
    @Published private(set) var owner: UUID?
    var inline: Bool { owner != nil }
    func takes(_ id: UUID) { if owner != id { owner = id; unsent = "" } }
    func leaves(_ id: UUID) { if owner == id { owner = nil; boxOpen = false } }
    enum Want { case type, listen }
    @Published var want: Want?
    /// Today's own box is in use, so the bar under the page makes way for it.
    @Published var boxOpen = false
    /// Words typed on Today and not sent yet, shown in the bar.
    @Published var unsent = ""
    /// The question in `ready` is for Today's page, not the panel.
    private(set) var readyHere = false

    /// A page with one job and its own button at the bottom: on iPhone the bars make room for it, as drawn (0.31).
    @Published private(set) var full = false

    func arrived(_ about: AskAbout?, full: Bool = false) {
        if here != about {
            here = about
            // The conversation beside the page goes along to the next one.
            if let about, open, let t = talk, t.about != about { talk = Talk(about: about, discussion: t.discussion) }
        }
        if self.full != full { self.full = full }
    }

    /// Opens the conversation where it was left, about the page.
    func start(_ store: MeetingStore, about: AskAbout? = nil, listen: Bool = false, asking: String? = nil, spoken: Bool = false) {
        // Listening by itself is a call (0.84).
        if listen { JonasCall.shared.start(store); return }
        if inline, about == nil || about == here {
            if let asking { readySpoken = spoken; readyHere = true; ready = asking } else { want = listen ? .listen : .type }
            return
        }
        readyHere = false
        listening = listen
        readySpoken = spoken
        ready = asking
        begin(about ?? here ?? AskAbout(), store)
        open = true
    }

    /// Asks about words selected on a page. A conversation about that page goes on; one about another page is put away.
    func ask(_ words: String, about: AskAbout, _ store: MeetingStore) {
        guard let q = AskQuote(words, from: about.source(store)) else { return }
        listening = false
        if inline, about == here { quote = q; want = .type; return }
        if talk?.about != about { begin(about, store) }
        quote = q
        open = true
    }

    func tookListening() -> Bool { defer { listening = false }; return listening }

    /// The \u{2715} on the chip: about everything, in the same conversation.
    func everything(_ store: MeetingStore) { begin(AskAbout(), store) }

    /// Closed. It's always there to go on with, so nothing is left waiting in the bar.
    func putDown(_ store: MeetingStore) { open = false; talk = nil }

    /// The one conversation (0.75), about the page it's opened on.
    private func begin(_ about: AskAbout, _ store: MeetingStore) {
        let id = TodayThread.id()
        talk = Talk(about: about, discussion: store.discussions.first { $0.id == id } ?? Discussion(id: id))
    }
}

/// Ask or find on every page (0.31). On iPhone the bar is under the page, beside Record (`PlacesView.bottom`); on iPad and Mac it's at the top right.
struct AskSpot: ViewModifier {
    let about: AskAbout?
    let phone: Bool
    var full = false
    /// The page has the bar in its own top row.
    var own = false
    /// On a page with a back button (iPad): in the same row.
    var inBar = false
    /// The first pages open the page that finds things too.
    var find: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var ask = AskAnywhere.shared

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if !phone, !own, !inRow, let about, !ask.open, UndoCenter.shared.telling == nil {
                    HStack {
                        Spacer(minLength: 0)
                        bar(about)
                    }
                    .padding(.horizontal, 28).padding(.top, 22)
                    .background(Theme.ground)
                }
            }
            .modifier(AskInBar(on: inRow && !phone && !ask.open, bar: about.map { AnyView(bar($0)) }))
            .environment(\.talkAbout, phone ? about : nil).environment(\.pageTop, about?.top)
            .environment(\.askSelected, { words in ask.ask(words, about: about ?? AskAbout(), store) })
            .onAppear { ask.arrived(about, full: full) }
            .onChange(of: about) { _, now in ask.arrived(now, full: full) }
    }
}

extension AskSpot {
    private var inRow: Bool {
        #if os(iOS)
        return inBar
        #else
        return false
        #endif
    }

    private func bar(_ about: AskAbout) -> some View {
        Group {
            AskField(text: about.field, small: true, gives: about.explains ? nil : about) { if about.isEverything, !about.meetings, about.says == nil, let find { find() } else { ask.start(store, about: about) } } talk: { ask.start(store, about: about, listen: true) } say: { ask.start(store, about: about, asking: $0) }
        }
        .frame(width: 290)
    }
}

/// Ask or find beside the back button on iPad.
private struct AskInBar: ViewModifier {
    let on: Bool
    let bar: AnyView?
    func body(content: Content) -> some View {
        #if os(iOS)
        content.toolbar {
            if on, let bar {
                if #available(iOS 26, *) { ToolbarItem(placement: .topBarTrailing) { bar }.sharedBackgroundVisibility(.hidden) } else { ToolbarItem(placement: .topBarTrailing) { bar } }
            }
        }
        #else
        content
        #endif
    }
}

/// The conversation itself, in the sheet or beside the page.
struct AskPanel: View {
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var ask = AskAnywhere.shared

    var body: some View {
        NavigationStack {
            if let t = ask.talk {
                // The newest copy: it may have been answered after it was put down.
                DiscussionView(anywhere: t.about, only: true, discussion: store.discussions.first { $0.id == t.discussion.id } ?? t.discussion)
                    .id(t.discussion.id)
            } else { Color.clear.screenBackground() }
        }
    }
}
