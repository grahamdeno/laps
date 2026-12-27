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

    /// The page a route opens. Nil: a page with a conversation, or a bar of its own where the button would be, so it isn't shown.
    @MainActor static func page(_ r: DeskRoute, _ store: MeetingStore) -> AskAbout? {
        func project(_ n: String, _ viewing: String? = nil) -> AskAbout {
            let name = store.project(named: n)?.name ?? n
            return name.isEmpty ? AskAbout() : AskAbout(scope: .project(name), title: name, viewing: viewing)
        }
        switch r {
        case .discussion, .newDiscussion, .thread, .askAbout, .changeRisks, .find, .update, .settle, .discussions: return nil
        case .make(let k, let p): return k == .practice ? nil : project(p)
        case .jobStart(_, let p): return project(p)
        case .project(let n), .status(let n), .jiraProject(let n): return project(n)
        case .productArea(let p, let a):
            let team = store.knowHow.areas.first { $0.id == a }?.name
            return project(p, team.map { "the \($0) team's part of it" })
        case .meeting(let id):
            guard let m = store.meeting(id) else { return AskAbout() }
            return AskAbout(scope: .meeting(id), title: m.title)
        case .person(let n): return AskAbout(title: n, viewing: "the page about \(TeamName.owner(n)): their work and what they were asked for")
        case .area(let id):
            guard let a = store.knowHow.areas.first(where: { $0.id == id }) else { return AskAbout() }
            return AskAbout(title: a.name, viewing: "the page about the \(a.name) team")
        case .jiraItem(let k):
            guard let i = store.jira.items.first(where: { $0.key == k }) else { return AskAbout() }
            return AskAbout(title: k, viewing: "the Jira item \(k), \u{201C}\(i.summary)\u{201D}")
        case .map(let id):
            guard let m = store.mapBook.maps.first(where: { $0.id == id }) else { return AskAbout() }
            return AskAbout(title: m.title, viewing: "the map \u{201C}\(m.title)\u{201D}")
        default: return AskAbout()
        }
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
        /// A project's one conversation (0.22).
        var thread: String?
        static func == (a: Talk, b: Talk) -> Bool { a.discussion.id == b.discussion.id && a.about == b.about }
    }

    @Published private(set) var talk: Talk?
    @Published var open = false
    /// The page on screen. Nil: it has no button.
    @Published private(set) var here: AskAbout?
    /// Words selected on a page, for the next question (0.28).
    @Published var quote: AskQuote?
    /// Opened by holding the button: it listens at once.
    private(set) var listening = false

    func arrived(_ about: AskAbout?) { if here != about { here = about } }

    /// Picks up the conversation that was put down, else starts one about the page.
    func start(_ store: MeetingStore, about: AskAbout? = nil, listen: Bool = false) {
        listening = listen
        if about != nil || talk == nil { begin(about ?? here ?? AskAbout(), store) }
        open = true
    }

    /// Asks about words selected on a page. A conversation about that page goes on; one about another page is put away.
    func ask(_ words: String, about: AskAbout, _ store: MeetingStore) {
        guard let q = AskQuote(words, from: about.source(store)) else { return }
        listening = false
        if talk?.about != about { begin(about, store) }
        quote = q
        open = true
    }

    func tookListening() -> Bool { defer { listening = false }; return listening }

    /// The \u{2715} on the chip: ask about everything. A new conversation, so the earlier one keeps its own subject.
    func everything(_ store: MeetingStore) { begin(AskAbout(), store) }

    func end() { open = false; talk = nil }

    /// Closed without a question: there's nothing to come back to.
    func putDown(_ store: MeetingStore) {
        open = false
        if let t = talk, answers(store) == 0, !(store.discussions.contains { $0.id == t.discussion.id }) { talk = nil }
    }

    func answers(_ store: MeetingStore) -> Int {
        guard let id = talk?.discussion.id else { return 0 }
        return store.discussions.first { $0.id == id }?.turns.filter { $0.answer != nil }.count ?? 0
    }

    private func begin(_ about: AskAbout, _ store: MeetingStore) {
        var thread: String?
        var found: Discussion?
        if case .project(let p) = about.scope, about.viewing == nil, store.isOn(.thread) {
            thread = p
            found = store.askDiscussions.filter { d in
                guard case .project(let n) = d.scopeValue else { return false }
                return MeetingLibrary.key(n) == MeetingLibrary.key(p)
            }.max { $0.updatedAt < $1.updatedAt }
        }
        talk = Talk(about: about, discussion: found ?? Discussion(scope: about.scope), thread: thread)
    }
}

/// The button, or the bar of the conversation that was put down. On every page (`PlaceRoutes`).
struct AskSpot: ViewModifier {
    let about: AskAbout?
    let phone: Bool
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var ask = AskAnywhere.shared

    func body(content: Content) -> some View {
        content
            // Room under the last line, so the button never covers it.
            .contentMargins(.bottom, about == nil || ask.open ? 0 : 76, for: .scrollContent)
            .overlay(alignment: .bottomTrailing) { if about != nil, !ask.open { spot.padding(.horizontal, 16).padding(.bottom, 12) } }
            .environment(\.askSelected, { words in ask.ask(words, about: about ?? AskAbout(), store) })
            .onAppear { ask.arrived(about) }
            .onChange(of: about) { _, now in ask.arrived(now) }
    }

    @ViewBuilder private var spot: some View {
        if let t = ask.talk { bar(t).frame(maxWidth: phone ? .infinity : 380) } else { button }
    }

    private var button: some View {
        Label("Ask", systemImage: "sparkles").font(Theme.heading()).foregroundStyle(Theme.onAccent).lineLimit(1)
            .padding(.horizontal, 20).frame(minHeight: 52)
            .background(Capsule().fill(Theme.accent)).overlay(Capsule().strokeBorder(Theme.rail, lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture { ask.start(store, about: about) }
            .onLongPressGesture(minimumDuration: 0.35) { ask.start(store, about: about, listen: true) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ask").accessibilityAddTraits(.isButton)
            .accessibilityHint(about.map { $0.isEverything ? "Opens a conversation" : "Opens a conversation about \($0.title)" } ?? "")
            .accessibilityAction { ask.start(store, about: about) }
            .accessibilityAction(named: "Talk") { ask.start(store, about: about, listen: true) }
    }

    private func bar(_ t: AskAnywhere.Talk) -> some View {
        let n = ask.answers(store)
        return HStack(spacing: 10) {
            Button { ask.start(store) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(Theme.accentText).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.about.isEverything ? "Your conversation" : "About \(t.about.title)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(n == 0 ? "Tap to go on" : "\(n) \(n == 1 ? "answer" : "answers"). Tap to go on").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button("End") { ask.end() }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                .accessibilityHint("It stays in Discussions")
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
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
                DiscussionView(anywhere: t.about, thread: t.thread, discussion: store.discussions.first { $0.id == t.discussion.id } ?? t.discussion)
                    .id(t.discussion.id)
            } else { Color.clear.screenBackground() }
        }
    }
}
