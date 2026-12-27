import SwiftUI

/// Ask, as a discussion (0.8.5): a thread of questions and answers about your meetings, follow-ups that carry the
/// earlier turns, one-tap suggested follow-ups, a scope you can change mid-thread, and answers you can turn into an
/// action or a project question. Kept in discussions.json.
struct DiscussionView: View {
    @EnvironmentObject private var store: MeetingStore
    /// An answer came in while this screen was open, so Drive has something new to keep (0.9.1).
    @State private var answeredHere = false
    /// Opened beside the risks, to change them by talking (0.17).
    private let risks: Bool
    /// A project's one conversation (0.22): it says what changed since, and keeps older turns folded.
    private var thread: String? = nil
    /// Opened from the button on every page (0.27): what the page is about.
    private var anywhere: AskAbout? = nil
    @State private var since: [String] = []
    @State private var showOlder = false
    @State private var discussion: Discussion
    @State private var draft = ""
    @State private var working = false
    @State private var startQuestion: String?
    @State private var added: Set<UUID> = []
    @FocusState private var typing: Bool
    @StateObject private var voice = VoiceTalk()
    @State private var queued: String?
    /// The turn whose card just grew, to scroll its buttons into view.
    @State private var showing: UUID?

    /// A new discussion, optionally starting with a question.
    init(start question: String = "", scope: DiscussionScope = .all, risks: Bool = false) {
        self.risks = risks
        _discussion = State(initialValue: Discussion(scope: scope))
        _startQuestion = State(initialValue: question.trimmingCharacters(in: .whitespaces).isEmpty ? nil : question)
    }

    /// An existing discussion.
    init(discussion: Discussion) {
        risks = false
        _discussion = State(initialValue: discussion)
        _startQuestion = State(initialValue: nil)
    }

    /// Over or beside the page it's about.
    init(anywhere about: AskAbout, thread project: String?, discussion: Discussion) {
        risks = false
        thread = project
        anywhere = about
        _discussion = State(initialValue: discussion)
        _startQuestion = State(initialValue: nil)
    }

    /// The project's conversation, picked up where it was left.
    init(thread project: String, existing: Discussion?) {
        risks = false
        thread = project
        _discussion = State(initialValue: existing ?? Discussion(scope: .project(project)))
        _startQuestion = State(initialValue: nil)
    }

    private var older: Int { thread == nil || showOlder ? 0 : max(0, discussion.turns.count - 8) }
    private var scope: DiscussionScope { discussion.scopeValue }
    private var inScope: [Meeting] { scope.meetings(store.keptMeetings) }
    private var projectNames: [String] { store.projects.map(\.name).sorted() }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let anywhere { aboutRow(anywhere) } else { header }
                    if discussion.turns.isEmpty && !working {
                        if voice.phase == .idle, !risks, anywhere == nil { JonasWave().frame(height: 200) }
                        Text(risks ? "Say it your way, like \u{201C}merge the two about testing and give it to Dana\u{201D}. You confirm every change with a tap."
                             : "Ask anything about your meetings, or say what changed (\u{201C}that's done\u{201D}). You confirm every change with a tap.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        starters
                    }
                    turnList
                    Text("Your questions, the earlier turns of this discussion, and the meetings' summaries, briefs and matching transcripts go to the AI to answer.")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .padding(.top, 4)
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: discussion.turns.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: showing) { _, id in
                guard let id else { return }
                showing = nil
                // Once the field is on screen.
                Task { try? await Task.sleep(nanoseconds: 250_000_000); withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
            }
            .onChange(of: working) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
        }
        .safeAreaInset(edge: .bottom) { replyBar }
        // Another screen or device answered or changed this discussion: show the newer copy.
        .onChange(of: store.discussions) { _, list in
            if !working, let d = list.first(where: { $0.id == discussion.id }), d.updatedAt > discussion.updatedAt { discussion = d }
        }
        .onDisappear {
            queued = nil
            voice.cancel()
            // Kept in Google Docs when Drive is on: on the meeting's Doc, or in "Jonas discussions" (0.9.1).
            guard answeredHere, discussion.turns.contains(where: { $0.answer != nil }) else { return }
            if case .meeting(let id) = scope, let m = store.meeting(id) { GoogleDrive.shared.exportIfOn(m, store: store) }
            else { GoogleDrive.shared.saveDiscussionsIfOn(store) }
        }
        .screenBackground()
        .navigationTitle(anywhere != nil ? "Ask" : thread.map { "Talk about \($0)" } ?? (discussion.turns.isEmpty ? "Ask" : "Discussion"))
        .inlineTitle()
        .toolbar {
            if anywhere == nil { ToolbarItem(placement: .primaryAction) { scopeMenu } } else {
                ToolbarItem(placement: .primaryAction) { Button("Close") { AskAnywhere.shared.putDown(store) }.accessibilityHint("Keeps it, to go on with later") }
            }
        }
        .onAppear {
            if let thread, since.isEmpty, let last = discussion.turns.last, let p = store.project(named: thread) { since = SinceAsked.lines(p, since: last.askedAt) }
            if let q = startQuestion {
                startQuestion = nil
                if q.hasSuffix(": ") || q.trimmingCharacters(in: .whitespaces).isEmpty {
                    draft = ""
                    typing = true
                } else {
                    send(q)
                }
            } else if discussion.turns.isEmpty, !risks, anywhere == nil {   // beside the risks, or over a page, the keyboard would cover them
                typing = true
            }
            if anywhere != nil, AskAnywhere.shared.tookListening() {
                Task { await voice.begin(terms: heardTerms()); voice.latch() }
            }
        }
    }

    // MARK: Pieces

    @ViewBuilder private var turnList: some View {
        if older > 0 {
            Button("Show \(older) earlier") { showOlder = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        }
        ForEach(Array(discussion.turns.enumerated()).dropFirst(older), id: \.element.id) { n, turn in
            if thread != nil, n == 0 || !Calendar.current.isDate(discussion.turns[n - 1].askedAt, inSameDayAs: turn.askedAt) {
                Text(turn.askedAt.formatted(.dateTime.month(.abbreviated).day())).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
            }
            turnView(turn).id(turn.id)
        }
        if !since.isEmpty {
            DeskCard(title: "SINCE YOU LAST ASKED") { ForEach(since, id: \.self) { Text($0).font(Theme.callout).foregroundStyle(Theme.ink) } }
        }
    }


    /// "About ORION \u{2715}": the page it was opened on; taking it off asks about everything.
    private func aboutRow(_ a: AskAbout) -> some View {
        HStack(spacing: 8) {
            Text("About").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            if a.isEverything { Text("everything").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink) } else {
                Button { AskAnywhere.shared.everything(store) } label: {
                    HStack(spacing: 6) {
                        Text(a.title).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "xmark").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                    }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Capsule().fill(Theme.surfaceRaised)).contentShape(Capsule())
                }
                .buttonStyle(.plain).disabled(working)
                .accessibilityLabel("About \(a.title). Ask about everything instead")
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(inScope.count) \(inScope.count == 1 ? "MEETING" : "MEETINGS") · \(scope.words(store.keptMeetings).uppercased())").sectionLabel()
            // Once there's a question it's right below, so it isn't said twice (0.18).
            if discussion.turns.isEmpty {
                Text(risks ? "What should change?" : "Ask your meetings").font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var starters: some View {
        let list: [String] = {
            if risks { return ["Which of these risks are really the same one?", "Who should have the risks nobody owns?", "Which risks are out of date?"] }
            switch scope {
            case .project(let p): return ["Where does \(p) stand?", "What's still open on \(p)?", "What did we decide about \(p)?"]
            case .meeting: return ["What was decided?", "What do I owe, and to whom?", "What should I follow up on?"]
            case .all: return ["What do I owe this week?", "What changed since Monday?", "What's at risk right now?"]
            }
        }()
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(list, id: \.self) { q in chip(q) { send(q) } }
        }
    }

    private var scopeMenu: some View {
        Menu {
            Picker("Look at", selection: Binding(get: { discussion.scope }, set: { setScope(DiscussionScope(raw: $0)) })) {
                Text("All meetings").tag(DiscussionScope.all.raw)
                ForEach(projectNames, id: \.self) { p in Text(p).tag(DiscussionScope.project(p).raw) }
                if case .meeting(let id) = scope { Text(scope.words(store.keptMeetings)).tag(DiscussionScope.meeting(id).raw) }
            }
        } label: {
            Label(scope.words(store.keptMeetings), systemImage: "line.3.horizontal.decrease.circle")
                .labelStyle(.titleAndIcon)
                .font(Theme.caption.weight(.semibold))
        }
        .accessibilityLabel("Meetings to look at: \(scope.words(store.keptMeetings))")
    }

    private func setScope(_ s: DiscussionScope) {
        guard s.raw != discussion.scope else { return }
        discussion.scope = s.raw
        if !discussion.turns.isEmpty { store.saveDiscussion(discussion) }
        Platform.announce("Looking at \(s.words(store.keptMeetings))")
    }

    @ViewBuilder private func turnView(_ t: Discussion.Turn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("YOU ASKED" + (t.scopeWords.map { " · \($0.uppercased())" } ?? "")).sectionLabel()
                    Text(t.question).font(Theme.heading()).foregroundStyle(Theme.ink).textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }
            if let a = t.answer {
                VStack(alignment: .leading, spacing: 10) {
                    Text(BriefCard.markdown(a)).foregroundStyle(Theme.ink).textSelection(.enabled)
                    if let c = t.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: { store.keepChange($0); answeredHere = true }, onEdit: { showing = t.id }) }
                    if let action = t.action { actionRow(action, turn: t) }
                    turnMenu(t)
                    ThumbBar(kind: "answer", target: t.id.uuidString, text: a, project: { if case .project(let p) = scope { return p } else { return nil } }(),
                             meetingID: { if case .meeting(let id) = scope { return id } else { return nil } }(), fix: working ? nil : { send($0) })
                }
                .glassCard()
                if let f = t.followUps, !f.isEmpty, t.id == discussion.turns.last?.id {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ASK NEXT").sectionLabel()
                        ForEach(f, id: \.self) { q in chip(q) { send(q) } }
                    }
                }
            } else if let e = t.error {
                VStack(alignment: .leading, spacing: 8) {
                    Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    Button("Try again") { retry(t) }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44)
                }
            } else if working {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accentText)
                    Text("Reading your meetings…").foregroundStyle(Theme.inkSecondary)
                }
            } else {
                // The app closed before the answer came back (Fable, 0.8.5).
                HStack(spacing: 8) {
                    Text("No answer yet.").foregroundStyle(Theme.inkSecondary)
                    Button("Try again") { retry(t) }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func actionRow(_ action: String, turn: Discussion.Turn) -> some View {
        let target = meetingForAction()
        return VStack(alignment: .leading, spacing: 6) {
            Text("SUGGESTED ACTION").sectionLabel()
            Text(action).font(Theme.callout).foregroundStyle(Theme.ink)
            if added.contains(turn.id) || alreadyAdded(action, to: target) {
                Label("Added to your actions", systemImage: "checkmark").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            } else if let m = target {
                Button {
                    store.addAction(action, to: m.id)
                    added.insert(turn.id)
                    Platform.announce("Added to your actions")
                } label: {
                    Label("Add to my actions", systemImage: "plus.circle").font(Theme.callout.weight(.semibold))
                }
                .foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
                .accessibilityHint("Adds it under \(m.title)")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
    }

    private func alreadyAdded(_ action: String, to m: Meeting?) -> Bool {
        guard let m else { return false }
        let k = MeetingTopics.key(action)
        return (m.actions ?? []).contains { MeetingTopics.key($0.text) == k }
    }

    /// Where an added action is kept: the meeting in scope, or the newest meeting in scope.
    private func meetingForAction() -> Meeting? {
        inScope.max { $0.startedAt < $1.startedAt }
    }

    private func turnMenu(_ t: Discussion.Turn) -> some View {
        HStack(spacing: 14) {
            Button {
                Platform.pasteboardString = "Q: \(t.question)\n\n\(t.answer ?? "")"
                Platform.announce("Copied")
            } label: { Label("Copy", systemImage: "doc.on.doc") }
            if let a = t.answer {
                Button { voice.say(a) } label: { Label("Listen", systemImage: "speaker.wave.2") }
            }
            if !projectNames.isEmpty {
                Menu {
                    ForEach(projectNames, id: \.self) { p in
                        Button(p) { store.addQuestion(t.question, toProject: p); Platform.announce("Added to \(p) questions") }
                    }
                } label: { Label("Add to questions", systemImage: "questionmark.bubble") }
            }
        }
        .font(Theme.caption.weight(.semibold))
        .foregroundStyle(Theme.accentText)
        .frame(minHeight: 44)
    }

    private func chip(_ q: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(q).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .disabled(working)
    }

    private var replyBar: some View {
        VStack(spacing: 0) {
            VoiceStatus(voice: voice)
            typeBar
        }
        .background(Theme.surface)
    }

    private var typeBar: some View {
        HStack(spacing: 8) {
            TextField(discussion.turns.isEmpty ? "Ask a question" : "Ask a follow-up", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
            TalkButton(voice: voice, terms: heardTerms, send: spoke)
            Button { send(draft) } label: {
                Image(systemName: "arrow.up")
                    .font(Theme.iconLarge)
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.accent)).platinumRailCircle()
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(working || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(discussion.turns.isEmpty ? "Ask" : "Ask follow-up")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
    }

    // MARK: Talking (0.9.7)

    private func heardTerms() -> [String] { store.projects.map(\.name) + store.people.map(\.name) + store.glossary.map(\.term) }

    /// Something said out loud. When an answer is still coming, it's asked next.
    private func spoke(_ said: String) {
        if working { queued = [queued, said].compactMap { $0 }.joined(separator: " ") } else { send(said, spoken: true) }
    }

    private func askQueued() {
        guard let q = queued else { return }
        queued = nil
        send(q, spoken: true)
    }

    // MARK: Asking

    private func send(_ text: String, spoken: Bool = false) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !working else { return }
        draft = ""
        let turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, scopeWords: scope.words(store.keptMeetings))
        discussion.turns.append(turn)
        discussion.updatedAt = Date()
        since = []
        if thread != nil { store.used(Feature.thread.rawValue) }
        store.saveDiscussion(discussion)
        // What was confirmed or undone since goes with the question.
        if let d = store.discussions.first(where: { $0.id == discussion.id }) { discussion = d }
        run(turn.id, spoken: spoken)
    }

    private func retry(_ t: Discussion.Turn) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == t.id }) else { return }
        discussion.turns[i].error = nil
        run(t.id)
    }

    private func run(_ id: UUID, spoken: Bool = false) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }) else { return }
        let q = discussion.turns[i].question
        let earlier = Array(discussion.turns[..<i])
        // A spoken answer uses the quicker model, so it starts sooner.
        guard let client = ClaudeClient.current(deep: !spoken) else {
            discussion.turns[i].error = ClaudeError.noKey.userMessage
            store.saveDiscussion(discussion)
            return
        }
        guard !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !inScope.isEmpty else {
            discussion.turns[i].error = inScope.isEmpty ? "No meetings to look at here. Try All meetings." : "Nothing to ask."
            store.saveDiscussion(discussion)
            return
        }
        working = true
        let voice = self.voice
        let aloud: Int? = spoken ? voice.startReply() : nil
        var onText: (@MainActor @Sendable (String) -> Void)?
        if let aloud { onText = { voice.hear(aloud, $0) } }
        let heard = onText
        Task {
            var reply: String?
            var failure: String?
            do {
                // Ask across all app data with lookups on the device (0.9.2).
                reply = try await AppLookup.answer(question: q, earlier: earlier, scope: scope, store: store, client: client, viewing: anywhere?.viewing, onText: heard)
            } catch { failure = ClaudeClient.message(for: error) }
            if let j = discussion.turns.firstIndex(where: { $0.id == id }) {
                if let reply {
                    let r = ChatProposal.read(reply, in: store.chatRecords(addTo: meetingForAction()?.id))
                    let p = DiscussionReply.parse(r.text)
                    discussion.turns[j].answer = p.answer
                    discussion.turns[j].changes = r.changes.isEmpty ? nil : r.changes
                    answeredHere = true
                    discussion.turns[j].followUps = p.followUps.isEmpty ? nil : p.followUps
                    // One card for a new action, not two.
                    discussion.turns[j].action = r.changes.contains { $0.known == .addAction } ? nil : p.action
                } else {
                    discussion.turns[j].error = failure
                }
                store.saveDiscussion(discussion)
            }
            if let aloud {
                let cards = !(discussion.turns.first { $0.id == id }?.changes ?? []).isEmpty
                voice.finish(aloud, extra: failure ?? (cards ? "Tap the card to confirm." : nil))
            }
            working = false
            askQueued()
        }
    }
}

/// A project's one conversation: the newest one about it, or a new one.
struct ThreadPage: View {
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @State private var found: Discussion?
    @State private var looked = false

    var body: some View {
        Group {
            if looked { DiscussionView(thread: project, existing: found) } else { Color.clear.screenBackground() }
        }
        // Looked up once: a newer one elsewhere must not swap the conversation while it's open.
        .onAppear { if !looked { found = newest; looked = true } }
    }
    private var newest: Discussion? {
        store.askDiscussions.filter { d in
            guard case .project(let p) = d.scopeValue else { return false }
            return MeetingLibrary.key(p) == MeetingLibrary.key(project) || store.project(named: project)?.matches(p) == true
        }.max { $0.updatedAt < $1.updatedAt }
    }
}

/// Ask from Home or a project shelf: a new discussion. "About COMET: …" scopes it to that project.
struct AskView: View {
    let initialQuestion: String
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let names = store.projects.map(\.name) + Set(store.keptMeetings.flatMap(MeetingLibrary.projects(of:))).sorted()
        let s = DiscussionScope.from(question: initialQuestion, projects: names)
        DiscussionView(start: s.question.isEmpty && initialQuestion.hasSuffix(": ") ? "" : s.question, scope: s.scope)
    }
}

/// Recent discussions, newest first, to pick one up again.
struct DiscussionListView: View {
    @EnvironmentObject private var store: MeetingStore
    let open: (Discussion?) -> Void

    var body: some View {
        List {
            Section {
                Button { open(nil) } label: {
                    Label("New discussion", systemImage: "plus.bubble").font(Theme.callout.weight(.semibold))
                        .foregroundStyle(Theme.accentText).frame(minHeight: 44)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            .listRowBackground(Theme.surface)
            if store.askDiscussions.isEmpty {
                Text("Your discussions appear here, so you can pick one up again.")
                    .foregroundStyle(Theme.inkSecondary)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(store.askDiscussions) { d in
                        Button { open(d) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(d.title).font(Theme.heading()).foregroundStyle(Theme.ink).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text("\(d.turns.count == 1 ? "1 question" : "\(d.turns.count) questions") · \(d.scopeValue.words(store.keptMeetings)) · \(d.updatedAt.formatted(.relative(presentation: .named)))")
                                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions { Button(role: .destructive) { store.deleteDiscussion(d.id) } label: { Label("Delete", systemImage: "trash") } }
                        .contextMenu { Button(role: .destructive) { store.deleteDiscussion(d.id) } label: { Label("Delete", systemImage: "trash") } }
                        .accessibilityAction(named: "Delete") { store.deleteDiscussion(d.id) }
                    }
                } header: { Text("RECENT · \(store.askDiscussions.count)").sectionLabel() }
                .listRowBackground(Theme.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Discussions")
        .inlineTitle()
    }
}
