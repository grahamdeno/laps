import SwiftUI
#if os(iOS)
import UIKit
#endif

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
    /// Today itself is the conversation (0.65).
    private var today: TodayPage? = nil
    /// Its box is in use, and how tall it is now.
    @State private var writing = false
    @State private var boxHeight: CGFloat = 0
    @State private var lastTurnHeight: CGFloat = 0
    private static let tail = "tail"
    @State private var since: [String] = []
    @State private var showOlder = false
    @State private var discussion: Discussion
    @State private var draft = ""
    @State private var working = false
    @State private var startQuestion: String?
    @State private var added: Set<UUID> = []
    @FocusState private var typing: Bool
    @StateObject private var voice = VoiceTalk()
    @State private var queued: NextQuestion?
    /// The answer whose changes were just read out loud: only those can take a spoken yes (0.62).
    @State private var readBack: UUID?
    /// The question at the top of the screen since it was asked here (0.27), and how much room it has.
    @State private var stage: UUID?
    /// Selected words the next question is about (0.28).
    @State private var quote: AskQuote?
    @State private var asked = 0
    @State private var placed = false
    @State private var room: CGFloat = 0
    @State private var stopped: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var still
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

    /// Today's page, with what's said on it.
    init(today: TodayPage, about: AskAbout, discussion: Discussion) {
        risks = false
        self.today = today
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

    /// In the panel beside a page, on iPad and Mac.
    private var beside: Bool {
        #if os(iOS)
        return anywhere != nil && today == nil && UIDevice.current.userInterfaceIdiom != .phone
        #else
        return anywhere != nil && today == nil
        #endif
    }
    private var older: Int { thread == nil || showOlder ? 0 : max(0, discussion.turns.count - 8) }
    /// An answer is coming, asked here or before this conversation was put down.
    private var busy: Bool { working || (discussion.turns.last.map { AskProgress.going[$0.id] != nil } ?? false) }
    private var scope: DiscussionScope { discussion.scopeValue }
    private var inScope: [Meeting] { scope.meetings(store.keptMeetings) }
    private var projectNames: [String] { store.projects.map(\.name).sorted() }

    var body: some View {
        ScrollViewReader { proxy in
            scroller
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            .onChange(of: asked) { _, _ in
                if today != nil { follow(proxy, after: 60); follow(proxy, after: 420); return }
                guard let id = stage else { return }
                Task {
                    // Once the question has its room, and again when the keyboard has gone.
                    for wait in [60, 400] as [UInt64] {
                        try? await Task.sleep(nanoseconds: wait * 1_000_000)
                        guard stage == id else { return }
                        withAnimation(still ? nil : .snappy) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
            // The box grew a line, or its suggestions went: the conversation moves with it.
            .onChange(of: boxHeight) { was, now in if typing, was > 0, abs(now - was) > 1, today != nil || !discussion.turns.isEmpty { follow(proxy) } }
            .onChange(of: typing) { _, on in
                guard today != nil else { return }
                if on { follow(proxy, after: 300) } else { AskAnywhere.shared.unsent = draft.trimmingCharacters(in: .whitespacesAndNewlines); writing = false }
            }
            // An answer: its end when it fits, else its start.
            .onChange(of: discussion.turns.last?.answer) { _, a in
                guard today != nil, a != nil, let id = discussion.turns.last?.id else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    withAnimation(still ? nil : .snappy) { if lastTurnHeight > room * 0.7 { proxy.scrollTo(id, anchor: .top) } else { proxy.scrollTo(Self.tail, anchor: .bottom) } }
                }
            }
            // The next thing comes after what was just settled.
            .onChange(of: today?.key) { was, _ in if was != nil, !discussion.turns.isEmpty { follow(proxy, after: 250) } }
            .task {
                if today != nil {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    if !placed, discussion.turns.count > 0 { proxy.scrollTo("todayItem", anchor: .top) }
                    placed = true
                    return
                }
                // Picked up again: at the newest question, not the oldest.
                try? await Task.sleep(nanoseconds: 60_000_000)
                if !placed, stage == nil, discussion.turns.count > 1, let id = discussion.turns.last?.id { proxy.scrollTo(id, anchor: .top) }
                placed = true
            }
            .onChange(of: showing) { _, id in
                guard let id else { return }
                showing = nil
                // Once the field is on screen.
                Task { try? await Task.sleep(nanoseconds: 250_000_000); withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if beside { closeRow } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Group { if let today, let anywhere { if boxShows { todayBar(today, anywhere) } } else { replyBar } }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { boxHeight = $0 }
        }
        .onChange(of: boxShows, initial: true) { _, on in if let today { AskAnywhere.shared.boxOpen = on && today.side == nil } }
        .onReceive(AskAnywhere.shared.$want) { w in
            guard today != nil, let w else { return }
            Task { AskAnywhere.shared.want = nil }
            openBox(listen: w == .listen)
        }
        .onAppear { if today != nil { AskAnywhere.shared.inline = true } }
        .onDisappear { if today != nil { AskAnywhere.shared.inline = false; AskAnywhere.shared.boxOpen = false; closeBox() } }
        // Another screen or device answered or changed this discussion: show the newer copy.
        .onChange(of: store.discussions) { _, list in
            if !working, let d = list.first(where: { $0.id == discussion.id }), d.updatedAt > discussion.updatedAt { discussion = d }
            if !busy { askQueued() }
        }
        .onDisappear {
            queued = nil
            voice.cancel()
            // Kept in Google Docs when Drive is on: on the meeting's Doc, or in "Jonas discussions" (0.9.1).
            guard answeredHere, discussion.turns.contains(where: { $0.answer != nil }) else { return }
            if case .meeting(let id) = scope, let m = store.meeting(id) { GoogleDrive.shared.exportIfOn(m, store: store) }
            else { GoogleDrive.shared.saveDiscussionsIfOn(store) }
        }
        // Words from an answer, asked about right here; words from the page beside it, when that's where they were selected.
        .environment(\.askSelected, { words in quote = AskQuote(words, from: "this conversation") })
        .onReceive(AskAnywhere.shared.$quote) { q in
            guard anywhere != nil, today == nil, let q else { return }
            quote = q
            Task { AskAnywhere.shared.quote = nil }
        }
        .onReceive(AskAnywhere.shared.$ready) { q in
            guard anywhere != nil, let q, !busy, AskAnywhere.shared.readyHere == (today != nil) else { return }
            Task { let out = AskAnywhere.shared.readySpoken; AskAnywhere.shared.ready = nil; if out { spoke(q) } else { send(q) } }
        }
        .background { if beside { Theme.surface.ignoresSafeArea() } }
        .screenBackground()
        #if os(iOS)
        .toolbar(anywhere == nil || today?.side != nil ? .automatic : .hidden, for: .navigationBar)
        #endif
        .navigationTitle(today != nil ? "" : anywhere != nil ? "Ask" : thread.map { "Talk about \($0)" } ?? (discussion.turns.isEmpty ? "Ask" : "Discussion"))
        .inlineTitle()
        .toolbar {
            if today != nil { ToolbarItem(placement: .automatic) { EmptyView() } } else if anywhere == nil { ToolbarItem(placement: .primaryAction) { scopeMenu } } else {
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
            if Demo.isOn, Demo.screen.hasPrefix("asking"), stage == nil { send("Who doesn't have a team yet?") }
            if anywhere != nil, today == nil, AskAnywhere.shared.tookListening() {
                Task { await voice.begin(terms: heardTerms()); voice.latch() }
            }
        }
    }

    @ViewBuilder private var scroller: some View {
        if let today {
            PullToRefresh(refresh: today.refresh) { todayContent(today) }.scrollDismissesKeyboard(.interactively)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if anywhere == nil { header }
                    if discussion.turns.isEmpty {
                        if voice.phase == .idle, !risks, anywhere == nil { JonasWave().frame(height: 200) }
                        Text(risks ? "Say it your way, like \u{201C}merge the two about testing and give it to Dana\u{201D}. You confirm every change with a tap."
                             : "Ask anything about your meetings, or say what changed (\u{201C}that's done\u{201D}). You confirm every change with a tap.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        starters
                        if let anywhere, !anywhere.isEverything { aboutRow(anywhere) }
                    }
                    turnList
                    Color.clear.frame(height: 1).id(Self.tail).accessibilityHidden(true)
                    // Said before the first question; Settings keeps it (0.27).
                    if discussion.turns.isEmpty {
                        Text("Your questions, the earlier turns of this discussion, and the meetings' summaries, briefs and matching transcripts go to the AI to answer.")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, anywhere == nil ? 16 : 20).padding(.top, anywhere == nil ? 16 : beside ? 8 : 26).padding(.bottom, 16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Today (0.65)

    @ViewBuilder private func todayContent(_ t: TodayPage) -> some View {
        Group {
            if let side = t.side {
                HStack(alignment: .top, spacing: 26) {
                    todayTalk(t).frame(maxWidth: .infinity, alignment: .topLeading)
                    side.frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else { todayTalk(t) }
        }
        .padding(.horizontal, t.side == nil ? 18 : 28).padding(.top, t.side == nil ? 6 : 16).padding(.bottom, t.side == nil ? 14 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What was settled and said earlier, then the one thing on top with what's said about it. The newest is always last.
    private func todayTalk(_ t: TodayPage) -> some View {
        var past = TodayThread.groups(discussion.turns.map(\.id))
        let current = past.last?.key == t.key ? past.removeLast().turns : []
        return VStack(alignment: .leading, spacing: 0) {
            t.header
            if !discussion.turns.isEmpty { t.links.padding(.bottom, 20) }
            ForEach(past) { g in
                VStack(alignment: .leading, spacing: 14) {
                    if !g.title.isEmpty {
                        Text(store.named((store.liveMatters().contains { $0.id == g.key } ? "" : "\u{2713} ") + g.title)).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    todayTurns(g.turns)
                }
                .padding(.bottom, 30)
            }
            t.item.id("todayItem")
            if !current.isEmpty { VStack(alignment: .leading, spacing: 18) { todayTurns(current) }.padding(.top, 6) }
            Color.clear.frame(height: 1).id(Self.tail).accessibilityHidden(true)
            if discussion.turns.isEmpty { t.links }
        }
    }

    private func todayTurns(_ ids: [UUID]) -> some View {
        ForEach(discussion.turns.filter { ids.contains($0.id) }) { turn in
            turnView(turn, before: nil).id(turn.id)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in if turn.id == discussion.turns.last?.id { lastTurnHeight = h } }
        }
    }

    /// The box, where the bar was: it grows upward, and the suggestions sit over it while it's empty.
    private func todayBar(_ t: TodayPage, _ a: AskAbout) -> some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            if empty, typing, !busy, quote == nil {
                TodaySuggestions(list: t.suggestions, send: { send($0) }, find: { closeBox(); t.find() }).padding(.top, 8)
                if discussion.turns.isEmpty { Text("What you write goes to the AI, with the records it needs.").font(Theme.caption).foregroundStyle(Theme.inkSecondary).padding(.top, 6) }
            }
            // On iPad and Mac, above the box: it used to sit over it (0.71). On iPhone the bar with Record shows it.
            if t.side != nil { InlineUndo().frame(maxWidth: 640).padding(.horizontal, 20).padding(.top, 6) }
            VoiceStatus(voice: voice, onStage: busy)
            if let next = queued { NextQuestionLine(next: next) { queued = nil } }
            if let quote { QuoteBar(quote: quote, send: { send($0) }, drop: { self.quote = nil }) }
            askBar(a)
        }
        .background(Theme.ground)
    }

    /// Opened from the bar under the page, or by itself while something is being said.
    private var boxShows: Bool { today != nil && (today?.side != nil || writing || voice.phase != .idle || queued != nil || quote != nil) }
    private func openBox(listen: Bool = false) {
        writing = true
        Task {
            // The field has to be on screen before it can be typed in.
            try? await Task.sleep(nanoseconds: 80_000_000)
            if listen { await voice.begin(terms: heardTerms()); voice.latch() } else { typing = true }
        }
    }
    private func closeBox() { typing = false; writing = false }

    /// The newest words end just over the box.
    private func follow(_ proxy: ScrollViewProxy, after wait: UInt64 = 0, animated: Bool = true) {
        Task {
            if wait > 0 { try? await Task.sleep(nanoseconds: wait * 1_000_000) }
            withAnimation(still || !animated ? nil : .snappy(duration: 0.22)) { proxy.scrollTo(Self.tail, anchor: .bottom) }
        }
    }

    // MARK: Pieces

    @ViewBuilder private var turnList: some View {
        if older > 0 {
            Button("Show \(older) earlier") { showOlder = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        }
        ForEach(Array(discussion.turns.enumerated()).dropFirst(older), id: \.element.id) { n, turn in
            if thread != nil, anywhere == nil || !Calendar.current.isDateInToday(turn.askedAt), n == 0 || !Calendar.current.isDate(discussion.turns[n - 1].askedAt, inSameDayAs: turn.askedAt) {
                Text(turn.askedAt.formatted(.dateTime.month(.abbreviated).day())).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
            }
            turnView(turn, before: n > 0 ? discussion.turns[n - 1] : nil)
                .modifier(AskStage(on: turn.id == stage, height: room))
                .id(turn.id)
        }
        if !since.isEmpty {
            DeskCard(title: "SINCE YOU LAST ASKED") { ForEach(since, id: \.self) { Text($0).font(Theme.callout).foregroundStyle(Theme.ink) } }
        }
    }


    /// iPad and Mac: always at the top of the panel, however far down the conversation is (0.41). Aside keeps it in the bar; the X ends it. Both keep it in Discussions.
    private var closeRow: some View {
        HStack(spacing: 0) {
            Text(anywhere.map { $0.isEverything ? "Your conversation" : "About \($0.title)" } ?? "").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Button { AskAnywhere.shared.putDown(store) } label: { Image(systemName: "minus").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Put it aside").accessibilityHint("Keeps it in the bar, to go on with later").help("Put it aside")
            Button { AskAnywhere.shared.end() } label: { Image(systemName: "xmark").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("End it").accessibilityHint("Stays in Discussions").help("End it")
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 4)
        .background { Theme.surface.ignoresSafeArea(edges: .top) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    /// "About ORION \u{2715}": the page it was opened on; taking it off asks about everything. Said before the first question; the bar says it after.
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
                .buttonStyle(.plain).disabled(busy)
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
            if !risks, store.isOn(.jobs) {
                Text("OR GIVE JONAS A JOB").sectionLabel().padding(.top, 8).accessibilityAddTraits(.isHeader)
                let project: String = { if case .project(let p) = scope { return p } else { return "" } }()
                ForEach([JobKind.agenda, .premortem, .themes], id: \.self) { k in chip(k.title) { AskAnywhere.shared.go = .jobStart(k, project) } }
            }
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

    private func turnView(_ t: Discussion.Turn, before: Discussion.Turn?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if t.id == stage, let before {
                EarlierButton {
                    showOlder = true
                    showing = before.id
                }
            }
            QuestionBubble(text: t.question)
            // Said when it changes: what the question looked at.
            if let s = t.scopeWords, let last = before?.scopeWords, s != last {
                Text(s).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let a = t.answer {
                VStack(alignment: .leading, spacing: 12) {
                    AnswerText(a)
                    if let c = t.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: { store.keepChange($0); answeredHere = true }, onEdit: { showing = t.id }) }
                    if let action = t.action { actionRow(action, turn: t) }
                    if let d = t.draft { MessageCard(draft: d, busy: busy, sent: { opened(t.id) }) }
                    ThumbBar(kind: "answer", target: t.id.uuidString, text: a, project: { if case .project(let p) = scope { return p } else { return nil } }(),
                             meetingID: { if case .meeting(let id) = scope { return id } else { return nil } }(), fix: busy ? nil : { send($0) }, before: AnyView(turnMenu(t)))
                }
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
            } else if let p = AskProgress.going[t.id] {
                AskWorking(progress: p, wave: today != nil ? 70 : min(130, max(70, room * 0.24)))
                if today != nil { WordButton("Stop") { stop() } }
            } else {
                // The app closed before the answer came back (Fable, 0.8.5).
                HStack(spacing: 8) {
                    Text(stopped.contains(t.id) ? "You stopped this one." : "No answer yet.").foregroundStyle(Theme.inkSecondary)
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

    /// People the question or its answer names, so a message to them is one tap.
    private func mentioned(_ t: Discussion.Turn) -> [String] {
        let said = KnowHow.plain(t.question + " " + (t.answer ?? "")), words = Set(said.split(separator: " ").map(String.init))
        return Array(store.everyone.filter { n in
            guard !store.isMe(n), let first = KnowHow.plain(n).split(separator: " ").first else { return false }
            return words.contains(String(first))
        }.prefix(6))
    }

    /// The message was opened in Teams or Mail.
    private func opened(_ id: UUID) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }) else { return }
        discussion.turns[i].draft?.openedAt = Date()
        store.saveDiscussion(discussion)
    }

    private func turnMenu(_ t: Discussion.Turn) -> some View {
        // Words where they fit, symbols where they don't.
        ViewThatFits(in: .horizontal) {
            if anywhere == nil { turnButtons(t, small: false).labelStyle(.titleAndIcon) }
            turnButtons(t, small: true).labelStyle(.iconOnly)
        }
    }

    private func turnButtons(_ t: Discussion.Turn, small: Bool) -> some View {
        HStack(spacing: small ? 0 : 14) {
            Button {
                Platform.pasteboardString = "Q: \(t.question)\n\n\(t.answer ?? "")"
                Platform.announce("Copied")
            } label: { Label("Copy", systemImage: "doc.on.doc").frame(minWidth: small ? 44 : nil, minHeight: 44).contentShape(Rectangle()) }
            if let a = t.answer {
                Button { voice.say(a) } label: { Label("Listen", systemImage: "speaker.wave.2").frame(minWidth: small ? 44 : nil, minHeight: 44).contentShape(Rectangle()) }
            }
            if t.answer != nil, t.draft == nil {
                Menu {
                    ForEach(mentioned(t), id: \.self) { n in Button(n) { send("Write a message to \(n) about this.") } }
                    Button("Someone else") { draft = "Write a message to "; typing = true }
                } label: { Label("Message", systemImage: "paperplane").frame(minWidth: small ? 44 : nil, minHeight: 44).contentShape(Rectangle()) }
                    .disabled(busy).accessibilityHint("Writes a Teams message or an email from this. You send it.")
            }
            if !projectNames.isEmpty {
                Menu {
                    ForEach(projectNames, id: \.self) { p in
                        Button(p) { store.addQuestion(t.question, toProject: p); Platform.announce("Added to \(p) questions") }
                    }
                } label: { Label("Add to questions", systemImage: "questionmark.bubble").frame(minWidth: small ? 44 : nil, minHeight: 44).contentShape(Rectangle()) }
            }
        }
        .font(Theme.caption.weight(.semibold))
        .foregroundStyle(Theme.accentText)
        .frame(minHeight: 44)
        .fixedSize()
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
        .disabled(busy)
    }

    private var replyBar: some View {
        VStack(spacing: 0) {
            // Above the box, never over it (0.64). Beside a page, the page shows it.
            if !beside { InlineUndo().padding(.horizontal, 16).padding(.top, 6) }
            VoiceStatus(voice: voice, onStage: busy)
            if let next = queued { NextQuestionLine(next: next) { queued = nil } }
            if let quote { QuoteBar(quote: quote, send: { send($0) }, drop: { self.quote = nil }) }
            typeBar
        }
        .background(anywhere == nil || beside ? Theme.surface : Theme.ground)
    }

    @ViewBuilder private var typeBar: some View { if let anywhere { askBar(anywhere) } else { plainBar } }

    /// The same bar as on every page, with the page's name in it (0.31).
    private func askBar(_ a: AskAbout) -> some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 10) {
            if today != nil { GivePlus(about: a).padding(.leading, 4) } else { Pic(.find, 20, color: Theme.inkSecondary).padding(.leading, 18) }
            let hint = busy ? "You can ask the next one" : today != nil && quote == nil ? a.field : quote != nil ? "Ask about this" : a.isEverything ? "Ask anything" : "Ask about \(a.title)"
            TextField(hint, text: $draft, prompt: Text(hint).foregroundStyle(Theme.inkSecondary), axis: .vertical)
                .textFieldStyle(.plain).font(Theme.Pic.plain).lineLimit(1...10).focused($typing).submitLabel(.send).returnSends($draft) { send(draft) }.padding(.vertical, 14)
            if empty, !busy { TalkButton(voice: voice, terms: heardTerms, send: spoke, plain: true) } else {
                SendOrStop(busy: busy, empty: empty, label: discussion.turns.isEmpty ? "Ask" : "Ask follow-up", send: { send(draft) }, stop: stop).scaleEffect(0.86).padding(.trailing, 2)
            }
        }
        // As tall as its words: the + fills whatever height it's given, and took the whole page (0.67).
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 54)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, today == nil ? 22 : 10)
        .frame(maxWidth: today?.side == nil ? .infinity : 760).frame(maxWidth: .infinity)
    }

    private var plainBar: some View {
        HStack(spacing: 8) {
            TextField(discussion.turns.isEmpty ? "Ask a question" : busy ? "You can ask the next one" : quote != nil ? "Ask about this" : "Ask a follow-up", text: $draft, axis: .vertical)
                .lineLimit(1...10)
                .focused($typing)
                .submitLabel(.send)
                .returnSends($draft) { send(draft) }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
            TalkButton(voice: voice, terms: heardTerms, send: spoke)
            SendOrStop(busy: busy, empty: draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       label: discussion.turns.isEmpty ? "Ask" : "Ask follow-up", send: { send(draft) }, stop: stop)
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
        // A plain yes or no answers the one change just read back (0.37).
        if !busy, let answer = SpokenYes.read(said), let last = discussion.turns.indices.last, let c = SpokenYes.meant(discussion.turns[last], now: { store.chatChange($0) }) {
            let keep: (ChatChange) -> Void = { store.keepChange($0); answeredHere = true; settledAloud($0, last) }
            if answer == .yes { ChatChanges.apply(c, store: store, keep: keep) } else { ChatChanges.decline(c, keep: keep) }
        } else if !busy, let answer = SpokenYes.read(said), let last = discussion.turns.indices.last, readBack == discussion.turns[last].id {
            // Only the ones that were read out loud.
            let keep: (ChatChange) -> Void = { store.keepChange($0); answeredHere = true; settledAloud($0, last) }
            for c in SpokenYes.several(discussion.turns[last], now: { store.chatChange($0) }) { if answer == .yes { ChatChanges.apply(c, store: store, keep: keep) } else { ChatChanges.decline(c, keep: keep) } }
        }
        send(said, spoken: true)
    }

    /// The answer after it knows what happened, so it can go on to the next thing.
    private func settledAloud(_ c: ChatChange, _ turn: Int) {
        guard discussion.turns.indices.contains(turn), let j = discussion.turns[turn].changes?.firstIndex(where: { $0.id == c.id }) else { return }
        discussion.turns[turn].changes?[j] = c
    }

    private func askQueued() {
        guard let q = queued else { return }
        queued = nil
        send(q.text, spoken: q.spoken)
    }

    /// Stops the answer that's coming. What was waiting goes back in the field.
    private func stop() {
        guard let t = discussion.turns.last, let p = AskProgress.going[t.id] else { return }
        p.stop()
        stopped.insert(t.id)
        working = false
        voice.stopSpeaking()
        if let q = queued { draft = q.text; queued = nil }
        Platform.announce("Stopped")
    }

    // MARK: Asking

    private func send(_ text: String, spoken: Bool = false) {
        var q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if let about = quote {
            quote = nil
            q = about.with(q)
        }
        if busy {
            queued = .adding(q, spoken: spoken, to: queued)
            if !spoken { draft = "" }
            return
        }
        if !spoken { draft = "" }
        #if os(iOS)
        typing = false   // the keyboard makes room for the answer
        #endif
        let turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, scopeWords: scope.words(store.keptMeetings))
        discussion.turns.append(turn)
        // Today keeps what it's about in sight; elsewhere the question goes to the top.
        if let today { TodayThread.tag(turn.id, key: today.key, title: today.title); AskAnywhere.shared.unsent = "" } else { stage = turn.id }
        asked += 1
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
        guard !busy else { return }
        discussion.turns[i].error = nil
        stopped.remove(t.id)
        if today == nil { stage = t.id }
        asked += 1
        run(t.id)
    }

    private func run(_ id: UUID, spoken: Bool = false) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }) else { return }
        let q = discussion.turns[i].question
        let earlier = Array(discussion.turns[..<i])
        if Demo.isOn, Demo.screen.hasPrefix("asking") { demoAnswer(id); return }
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
        let progress = AskProgress(id)
        if aloud == nil { Platform.announce("Working on it") }
        let heard: @MainActor @Sendable (String) -> Void = { more in
            progress.hear(more)
            if let aloud { voice.hear(aloud, more) }
        }
        progress.work(Task {
            var reply: String?
            var failure: String?
            do {
                // Ask across all app data with lookups on the device (0.9.2).
                reply = try await AppLookup.answer(question: q, earlier: earlier, scope: scope, store: store, client: client, viewing: AskAnywhere.shared.viewing(anywhere).map { store.shortNames($0) }, spoken: spoken,
                                                   onText: heard, onLooked: { progress.looked($0) })
            } catch { failure = ClaudeClient.message(for: error) }
            // Stopped, or asked again meanwhile: this one is over.
            guard progress.isGoing else { return }
            progress.finish()
            if let j = discussion.turns.firstIndex(where: { $0.id == id }) {
                if let reply {
                    let r = ChatProposal.read(reply, in: store.chatRecords(addTo: meetingForAction()?.id), receipt: discussion.turns.prefix(j).suffix(2).contains { ($0.changes ?? []).contains { store.chatChange($0).state == "done" } })
                    let m = ActionChatReply.parse(r.text)
                    let p = DiscussionReply.parse(m.draft == nil ? r.text : m.answer)
                    discussion.turns[j].answer = p.answer
                    var message = m.draft
                    // Names go to the AI short; the message gets the full name back.
                    message?.to = (m.draft?.to ?? []).map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 }
                    discussion.turns[j].draft = message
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
                let done = discussion.turns.first { $0.id == id }, cards = !(done?.changes ?? []).isEmpty
                let several = SpokenYes.several(done, now: { store.chatChange($0) })
                if failure == nil, !several.isEmpty { readBack = id }
                voice.finish(aloud, extra: failure ?? (SpokenYes.meant(done, now: { store.chatChange($0) }) != nil ? "Say yes to do it." : !several.isEmpty ? SpokenYes.readBack(several) : cards ? "Tap the card to confirm." : nil))
            }
            if aloud == nil { Platform.announce(failure == nil ? "The answer is ready" : "It didn't work") }
            working = false
            askQueued()
        })
    }

    /// The same screen without the AI, for the pictures.
    private func demoAnswer(_ id: UUID) {
        let p = AskProgress(id)
        p.looked(["Looked at your people and teams", "Looked at the open actions"])
        if Demo.screen == "asking" { return }
        if Demo.screen == "asking-answer" { p.hear(String(Demo.askingReply.prefix(230))); return }
        p.finish()
        let r = ChatProposal.read(Demo.askingReply, in: store.chatRecords())
        guard let j = discussion.turns.firstIndex(where: { $0.id == id }) else { return }
        discussion.turns[j].answer = DiscussionReply.parse(r.text).answer
        discussion.turns[j].changes = r.changes
        if Demo.screen == "asking-message" {
            discussion.turns[j].changes = nil
            discussion.turns[j].draft = MailDraft(kind: .email, to: ["Priya Shah"], subject: "Your team", body: "Priya, I have you leading Testing. Is that right, and who else is on the team?")
        }
        store.saveDiscussion(discussion)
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
