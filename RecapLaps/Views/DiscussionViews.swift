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
    /// The one conversation as a page of its own (0.75).
    private var page = false
    /// Everything said before, on any day and device, and which subject is shown.
    @State private var parts: [OneTalk.Part] = []
    @State private var only: String?
    @State private var most = 10
    /// Today: what was said earlier is folded to its last part, so the page starts with what needs doing (0.75).
    @State private var unfolded = false
    /// Opened from the button on every page (0.27): what the page is about.
    private var anywhere: AskAbout? = nil
    /// Today itself is the conversation (0.65).
    private var today: TodayPage? = nil
    /// Any other page on iPhone: the page comes first and its conversation goes on under it (0.82, drawing 102).
    private var under: PageAbove? = nil
    private var inPage: Bool { today != nil || under != nil }
    @State private var me = UUID()
    /// Asked here, but the answer was about one other thing (0.83, drawing 105): what it was taken to be about before. Only while this is open: after that each page shows its own part.
    @State private var moved: [UUID: OneTalk.Subject?] = [:]
    /// What a question could be about, for the user to say. And what they said.
    @State private var maybes: [UUID: [ThingRef]] = [:]
    @State private var picked: [UUID: ThingRef] = [:]
    /// How far the page is scrolled, as far as the buttons and the name need to know.
    @State private var spot = TalkSpot()
    /// Too narrow for the day and its side next to each other: half a laptop's screen (0.85).
    @State private var narrow = false
    /// The page is up and off the screen while something is typed.
    @State private var lifted = false
    @State private var saidBefore = 0
    /// Its box is in use, and how tall it is now.
    @State private var writing = false
    @State private var boxHeight: CGFloat = 0
    private static let tail = "tail"
    private static var besideBack: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarLeading
        #else
        return .navigation
        #endif
    }
    @State private var since: [String] = []
    @State private var discussion: Discussion
    @State private var draft = ""
    @State private var working = false
    @State private var startQuestion: String?
    @State private var added: Set<UUID> = []
    @FocusState private var typing: Bool
    @StateObject private var voice = VoiceTalk()
    @ObservedObject private var call = JonasCall.shared
    @State private var queued: NextQuestion?
    /// The answer whose changes were just read out loud: only those can take a spoken yes (0.62).
    @State private var readBack: UUID?
    /// The question at the top of the screen since it was asked here (0.27), and how much room it has.
    @State private var stage: UUID?
    /// Selected words the next question is about (0.28).
    @State private var quote: AskQuote?
    /// Photos and files that go with the next message (0.78).
    @State private var tray: [GiveDraft] = []
    @State private var picking: AddKind?
    @State private var trayProblem: String?
    @State private var over = false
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

    /// The one conversation (0.75): over or beside the page it's about, or a page of its own.
    init(anywhere about: AskAbout, page: Bool = false, only: Bool = false, start question: String = "", discussion: Discussion) {
        risks = false
        self.page = page
        anywhere = about
        _discussion = State(initialValue: discussion)
        _only = State(initialValue: only ? about.subject?.key : nil)
        _startQuestion = State(initialValue: question.trimmingCharacters(in: .whitespaces).isEmpty ? nil : question)
    }

    /// Today's page, with what's said on it.
    init(today: TodayPage, about: AskAbout, discussion: Discussion) {
        risks = false
        self.today = today
        anywhere = about
        _discussion = State(initialValue: discussion)
        _startQuestion = State(initialValue: nil)
    }

    /// A page with its conversation under it.
    init(under: PageAbove, about: AskAbout, discussion: Discussion) {
        risks = false
        self.under = under
        anywhere = about
        _discussion = State(initialValue: discussion)
        _only = State(initialValue: about.subject?.key)
        _most = State(initialValue: 1)
        _startQuestion = State(initialValue: nil)
    }

    /// In the panel beside a page, on iPad and Mac.
    private var beside: Bool {
        #if os(iOS)
        return anywhere != nil && !page && !inPage && UIDevice.current.userInterfaceIdiom != .phone
        #else
        return anywhere != nil && !page && !inPage
        #endif
    }
    /// The one conversation, not one from before or beside the risks (0.75).
    private var one: Bool { anywhere != nil && today == nil }
    private var shown: [OneTalk.Part] {
        let own = OneTalk.shown(parts, only: only, projects: store.projects.map(\.name))
        guard only != nil, !moved.isEmpty else { return own }
        let ids = Set(own.map(\.id))
        return parts.filter { ids.contains($0.id) || moved[$0.id] != nil }
    }
    /// The one other thing the last answer was about. Nil: still what the page is about.
    private var nowAbout: PageTop? {
        guard !moved.isEmpty, let t = discussion.turns.last, moved[t.id] != nil, let r = t.subject(in: discussion.scope)?.thing else { return nil }
        return store.top(r)
    }
    /// At the top of the conversation beside a page: what it's about.
    private var panelName: String { nowAbout?.name ?? (only != nil && only == anywhere?.subject?.key ? anywhere?.subject?.title : nil) ?? "You and Jonas" }
    private func isHere(_ t: Discussion.Turn) -> Bool { discussion.turns.contains { $0.id == t.id } }
    private func gather() { if anywhere != nil { parts = OneTalk.parts(store.discussions, today: discussion) } }
    /// An answer is coming, asked here or before this conversation was put down.
    private var busy: Bool { working || (discussion.turns.last.map { AskProgress.going[$0.id] != nil } ?? false) }
    /// The one conversation takes a question as about the page it's on; the others keep their own.
    private var scope: DiscussionScope { anywhere.map(\.scope) ?? discussion.scopeValue }
    private var inScope: [Meeting] { scope.meetings(store.keptMeetings) }
    private var projectNames: [String] { store.projects.map(\.name).sorted() }

    var body: some View {
        ScrollViewReader { proxy in
            scroller
            .modifier(ShowsWhatChanged(proxy: proxy))
            .onChange(of: today?.sideFirst ?? false) { _, on in if on, narrow { Task { try? await Task.sleep(nanoseconds: 60_000_000); withAnimation(still ? nil : .snappy) { proxy.scrollTo(Self.head, anchor: .top) } } } }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            .onChange(of: asked) { _, _ in
                guard let id = stage else { return }
                Task {
                    // Once the question has its room, and again when the keyboard has gone.
                    for wait in (inPage ? [60, 400, 300] : [60, 400]) as [UInt64] {
                        try? await Task.sleep(nanoseconds: wait * 1_000_000)
                        guard stage == id else { return }
                        withAnimation(still ? nil : .snappy) { toTop(proxy, id) }
                    }
                }
            }
            // The box grew a line, or its suggestions went: the conversation moves with it.
            .onChange(of: boxHeight) { was, now in if typing, was > 0, abs(now - was) > 1, !inPage, !discussion.turns.isEmpty { follow(proxy) } }
            .onChange(of: typing) { _, on in
                guard inPage else { return }
                lift(proxy, on)
                if !on { AskAnywhere.shared.unsent = draft.trimmingCharacters(in: .whitespacesAndNewlines); writing = false }
            }
            // The next thing comes after what was just settled.
            .onChange(of: today?.key) { was, _ in
                guard was != nil, !discussion.turns.isEmpty else { return }
                stage = nil
                Task { try? await Task.sleep(nanoseconds: 250_000_000); withAnimation(still ? nil : .snappy) { proxy.scrollTo("todayItem", anchor: .top) } }
            }
            .task {
                if today != nil {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    if !placed, discussion.turns.count > 0 { proxy.scrollTo("todayItem", anchor: .top) }
                    placed = true
                    return
                }
                // The page first; what was said is under it.
                if under != nil { placed = true; return }
                // Picked up again: the newest question at the top, its answer under it (0.78).
                if stage == nil, let id = one ? shown.last?.id : discussion.turns.count > 1 ? discussion.turns.last?.id : nil { stage = id }
                try? await Task.sleep(nanoseconds: 60_000_000)
                if !placed, let id = stage { toTop(proxy, id) }
                placed = true
            }
            .onChange(of: only) { _, _ in
                guard under == nil else { return }
                guard one else { follow(proxy, after: 60); return }
                stage = shown.last?.id
                if let id = stage { Task { try? await Task.sleep(nanoseconds: 60_000_000); toTop(proxy, id) } }
            }
            // Up: half way down the right edge, where a thumb rests. Down: in the middle, just over the box (his words, 2027-01-01).
            .overlay(alignment: .trailing) { if spot.farDown, !typing { farButton("arrow.up", "Back to the top") { proxy.scrollTo(Self.head, anchor: .top) }.padding(.trailing, 12).transition(.opacity) } }
            .overlay(alignment: .bottom) { if spot.farUp, !typing, today != nil ? !discussion.turns.isEmpty : !shown.isEmpty { farButton("arrow.down", "To the newest words") { proxy.scrollTo(Self.tail, anchor: .bottom) }.padding(.bottom, 10).transition(.opacity) } }
            .onChange(of: showing) { _, id in
                guard let id else { return }
                showing = nil
                // Once the field is on screen.
                Task { try? await Task.sleep(nanoseconds: 250_000_000); withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
            }
        }
        // The whole item comes and goes: one that starts out empty keeps its first width, and cuts the name to half a letter.
        .toolbar { if let top = nowAbout ?? under?.top, under != nil, spot.named || lifted { ToolbarItem(placement: Self.besideBack) { AsWideAsItNeeds(most: 196) { PageTopSmall(top: top) } } } }
        .safeAreaInset(edge: .top, spacing: 0) { if let under { if under.root, spot.named { nameRow(under.name) } } else if let today, today.side == nil, spot.named || nowAbout != nil && lifted { if let t = nowAbout { PageTopSmall(top: t).frame(maxWidth: .infinity, minHeight: 44).background { Theme.ground.ignoresSafeArea(edges: .top) } } else { nameRow("Today") } } else if one { VStack(spacing: 0) { if !page { closeRow }; subjectRow } } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Group { if let today, let anywhere { if boxShows { todayBar(today, anywhere) } } else if under != nil, let anywhere { if boxShows { pageBar(anywhere) } } else { replyBar } }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { boxHeight = $0 }
        }
        .onChange(of: boxShows, initial: true) { _, on in if let today { AskAnywhere.shared.boxOpen = on && today.side == nil } else if under != nil, AskAnywhere.shared.owner == me { AskAnywhere.shared.boxOpen = on } }
        .onReceive(AskAnywhere.shared.$want) { w in
            guard inPage, AskAnywhere.shared.owner == me, let w else { return }
            Task { AskAnywhere.shared.want = nil }
            openBox(listen: w == .listen)
        }
        .onAppear { if inPage { AskAnywhere.shared.takes(me) } }
        .onDisappear { if inPage { AskAnywhere.shared.leaves(me); closeBox() } }
        // Another screen or device answered or changed this discussion: show the newer copy.
        .onChange(of: store.discussions) { _, list in
            if !working, let d = list.first(where: { $0.id == discussion.id }), d.updatedAt > discussion.updatedAt { discussion = d }
            if one, !working { gather() }
            if !busy { askQueued() }
        }
        .onChange(of: discussion) { _, _ in if one { gather() } }
        .onDisappear {
            queued = nil
            voice.cancel()
            // Kept in Google Docs when Drive is on: on the meeting's Doc, or in "Jonas discussions" (0.9.1).
            guard answeredHere, discussion.turns.contains(where: { $0.answer != nil }) else { return }
            if anywhere == nil, case .meeting(let id) = scope, let m = store.meeting(id) { GoogleDrive.shared.exportIfOn(m, store: store) }
            else { GoogleDrive.shared.saveDiscussionsIfOn(store) }
        }
        // Words from an answer, asked about right here; words from the page beside it, when that's where they were selected.
        .environment(\.askSelected, { words in quote = AskQuote(words, from: "this conversation") })
        .onReceive(AskAnywhere.shared.$quote) { q in
            guard anywhere != nil, inPage ? AskAnywhere.shared.owner == me : AskAnywhere.shared.open, let q else { return }
            quote = q
            Task { AskAnywhere.shared.quote = nil }
        }
        .onReceive(AskAnywhere.shared.$ready) { q in
            guard anywhere != nil, let q, !busy, AskAnywhere.shared.readyHere == inPage, !inPage || AskAnywhere.shared.owner == me else { return }
            Task { let out = AskAnywhere.shared.readySpoken; AskAnywhere.shared.ready = nil; if out { spoke(q) } else { send(q) } }
        }
        .modifier(AttachHost(picking: $picking, problem: $trayProblem, over: $over, photo: addPhoto, file: addFile, drop: dropped, drops: today != nil || one))
        .onReceive(AskAnywhere.shared.$attach) { a in
            guard let a, today != nil || one, inPage ? !AskAnywhere.shared.open && AskAnywhere.shared.owner == me : AskAnywhere.shared.open else { return }
            Task {
                AskAnywhere.shared.attach = nil
                // The menu, or the sheet this is in, is still moving.
                try? await Task.sleep(nanoseconds: 700_000_000)
                if case .pick(let k) = a { attach(k) } else { attach(nil) }
            }
        }
        .onAppear { if Demo.attaching, tray.isEmpty, today != nil || one, let d = Demo.board() { put(d); draft = "Here\u{2019}s the whiteboard from this morning. Does it match what we have?" } }
        .background { if beside { Theme.surface.ignoresSafeArea() } }
        .screenBackground()
        #if os(iOS)
        .toolbar(anywhere == nil || page || today?.side != nil || under?.root == false ? .automatic : .hidden, for: .navigationBar)
        #endif
        .navigationTitle(under.map { !$0.root && spot.named && $0.top == nil && nowAbout == nil ? $0.name : "" } ?? (today != nil ? "" : anywhere != nil ? "You and Jonas" : (discussion.turns.isEmpty ? "Ask" : "Discussion")))
        .inlineTitle()
        .toolbar {
            if inPage { ToolbarItem(placement: .automatic) { EmptyView() } } else if page { ToolbarItem(placement: .automatic) { EmptyView() } } else if anywhere == nil { ToolbarItem(placement: .primaryAction) { scopeMenu } } else {
                ToolbarItem(placement: .primaryAction) { Button("Close") { AskAnywhere.shared.putDown(store) }.accessibilityHint("Keeps it, to go on with later") }
            }
        }
        .onChange(of: anywhere?.subject?.key) { _, k in if beside { only = k; moved = [:] } }
        .onAppear {
            if one { gather(); if under == nil { sinceAsked() } }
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
        }
    }

    /// The day's side, above or under it in a narrow window.
    @ViewBuilder private func beneath(_ t: TodayPage) -> some View {
        if let side = t.side { side.frame(maxWidth: .infinity, alignment: .topLeading).padding(.leading, 28).padding(.trailing, 28).padding(.top, 16).padding(.bottom, 24) }
    }

    @ViewBuilder private var scroller: some View {
        if let today {
            // The day's other half scrolls by itself: it stays when a message goes to the top (0.78).
            HStack(alignment: .top, spacing: 0) {
                PullToRefresh(refresh: today.refresh) {
                    VStack(alignment: .leading, spacing: 0) {
                        if narrow, today.sideFirst { beneath(today) }
                        todayContent(today)
                        if narrow, !today.sideFirst { beneath(today) }
                    }
                    .id(Self.head)
                }.scrollDismissesKeyboard(.interactively).modifier(TalkSpotWatch(spot: $spot))
                if !narrow, let side = today.side {
                    ScrollView { side.frame(maxWidth: .infinity, alignment: .topLeading).padding(.leading, 13).padding(.trailing, 28).padding(.top, 16).padding(.bottom, 24) }.frame(maxWidth: .infinity)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width < 680 } action: { narrow = $0 && today.side != nil }
        } else if let under {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let top = under.top, top.big { PageTopBig(top: top) }
                    under.content(!shown.isEmpty).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 18) {
                        if !shown.isEmpty {
                            if !lifted { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            turnList
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 8)
                    .frame(maxWidth: .infinity, minHeight: lifted ? room : nil, alignment: .topLeading)
                    .id(Self.talkTop)
                    Color.clear.frame(height: 1).id(Self.tail).accessibilityHidden(true)
                }
                .id(Self.head)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(TalkSpotWatch(spot: $spot))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if anywhere == nil { header }
                    if one ? shown.isEmpty : discussion.turns.isEmpty {
                        if voice.phase == .idle, !risks, anywhere == nil { JonasWave().frame(height: 200) }
                        Text(risks ? "Say it your way, like \u{201C}merge the two about testing and give it to Dana\u{201D}. You confirm every change with a tap."
                             : "Ask anything about your meetings, or say what changed (\u{201C}that's done\u{201D}). You confirm every change with a tap.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        starters
                    }
                    turnList
                    Color.clear.frame(height: 1).id(Self.tail).accessibilityHidden(true)
                    // Said before the first question; Settings keeps it (0.27).
                    if one ? parts.isEmpty : discussion.turns.isEmpty {
                        Text("Your questions, the earlier turns of this discussion, and the meetings' summaries, briefs and matching transcripts go to the AI to answer.")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, anywhere == nil ? 16 : 20).padding(.top, anywhere == nil || page ? 16 : 8).padding(.bottom, 16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
                .id(Self.head)
            }
            .modifier(TalkSpotWatch(spot: $spot))
        }
    }

    // MARK: A page and its conversation (0.82)

    private static let head = "head", talkTop = "talkTop"

    /// A tap in the box sends the page up and off the screen, so it starts with the conversation (0.82, his words 2027-01-01). Put away with nothing typed or said, the page comes back.
    private func lift(_ proxy: ScrollViewProxy, _ on: Bool) {
        if on {
            guard !lifted else { return }
            lifted = true
            saidBefore = discussion.turns.count
            Task {
                // Once the conversation has the room, and again when the keyboard is up.
                for wait in [60, 380] as [UInt64] {
                    try? await Task.sleep(nanoseconds: wait * 1_000_000)
                    guard lifted, typing || writing else { return }
                    withAnimation(still ? nil : .snappy(duration: 0.3)) { proxy.scrollTo(Self.talkTop, anchor: .top) }
                }
            }
        } else if lifted {
            let nothing = discussion.turns.count == saidBefore && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && tray.isEmpty && !busy
            if nothing { withAnimation(still ? nil : .snappy(duration: 0.3)) { proxy.scrollTo(today == nil ? Self.head : "todayItem", anchor: .top) } }
            Task { try? await Task.sleep(nanoseconds: 350_000_000); if !typing { lifted = false } }
        }
    }

    /// Shown from two thumb swipes away: back to the top, or to the newest words.
    private func farButton(_ symbol: String, _ words: String, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(still ? nil : .snappy(duration: 0.35)) { go() } } label: {
            Image(systemName: symbol).font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.link).frame(width: 46, height: 46)
                .background(Circle().fill(Theme.surface)).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1)).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(words).help(words)
    }

    /// The page's name, once its own title has gone up.
    private func nameRow(_ name: String) -> some View {
        Text(name).font(Theme.Pic.plain.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: .infinity, minHeight: 40)
            .background { Theme.ground.ignoresSafeArea(edges: .top) }.accessibilityHidden(true)
    }

    private func pageBar(_ a: AskAbout) -> some View {
        VStack(spacing: 0) {
            if parts.isEmpty, typing { Text("What you write goes to the AI, with the records it needs.").font(Theme.caption).foregroundStyle(Theme.inkSecondary).padding(.top, 6) }
            VoiceStatus(voice: voice, onStage: busy)
            if let next = queued { NextQuestionLine(next: next) { queued = nil } }
            if let quote { QuoteBar(quote: quote, send: { send($0) }, drop: { self.quote = nil }) }
            askBar(a)
        }
        .background(Theme.ground)
    }

    // MARK: Today (0.65)

    @ViewBuilder private func todayContent(_ t: TodayPage) -> some View {
        Group {
            todayTalk(t)
        }
        .padding(.leading, t.side == nil ? 18 : 28).padding(.trailing, t.side == nil ? 18 : 13).padding(.top, t.side == nil ? 6 : 16).padding(.bottom, t.side == nil ? 14 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What was settled and said earlier, then the one thing on top with what's said about it. The newest is always last.
    private func todayTalk(_ t: TodayPage) -> some View {
        var past = TodayThread.groups(discussion.turns)
        let current = past.last?.key == t.key ? past.removeLast().turns : []
        return VStack(alignment: .leading, spacing: 0) {
            t.header
            if let b = TodayThread.before(store.discussions) {
                WordButton("\(b.name)\u{2019}s conversation \u{203A}", quiet: true) { AskAnywhere.shared.go = .discussion(b.id) }.padding(.bottom, 12)
            }
            if !discussion.turns.isEmpty { t.links.padding(.bottom, 20) }
            if past.count > 1, !unfolded {
                WordButton("Earlier today: \(past.dropLast().flatMap(\.turns).count) more \u{203A}", quiet: true) { unfolded = true }.padding(.bottom, 12)
            }
            ForEach(unfolded ? past : Array(past.suffix(1))) { g in
                VStack(alignment: .leading, spacing: 14) {
                    if !g.title.isEmpty {
                        Text(store.named((store.liveMatters().contains { $0.id == g.key } ? "" : "\u{2713} ") + g.title)).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    todayTurns(g.turns)
                }
                .padding(.bottom, 30)
            }
            t.item.id("todayItem")
            VStack(alignment: .leading, spacing: 18) { if !current.isEmpty { todayTurns(current) } }.padding(.top, 6)
                .frame(maxWidth: .infinity, minHeight: lifted && t.side == nil ? room : nil, alignment: .topLeading).id(Self.talkTop)
            Color.clear.frame(height: 1).id(Self.tail).accessibilityHidden(true)
            if discussion.turns.isEmpty { t.links }
        }
    }

    private func todayTurns(_ ids: [UUID]) -> some View {
        ForEach(discussion.turns.filter { ids.contains($0.id) }) { turn in
            turnView(turn, before: nil).modifier(AskStage(on: turn.id == stage && turn.id == discussion.turns.last?.id, height: room + AttachedRow.height(turn.attached ?? []))).id(turn.id)
        }
    }

    /// The box, where the bar was: it grows upward, and the suggestions sit over it while it's empty.
    private func todayBar(_ t: TodayPage, _ a: AskAbout) -> some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            if empty, typing, !busy, quote == nil, tray.isEmpty {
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
    private var boxShows: Bool { inPage && !call.on && (today?.side != nil || writing || voice.phase != .idle || queued != nil || quote != nil || !tray.isEmpty) }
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

    // MARK: Photos and files with a message (0.78)

    private static func said(_ id: UUID) -> String { "said-" + id.uuidString }

    /// The newest message at the top. With a photo or file, its words are what goes there, with only the bottom edge of the picture over them.
    private func toTop(_ proxy: ScrollViewProxy, _ id: UUID) {
        let t = discussion.turns.first { $0.id == id } ?? shown.first { $0.id == id }?.turn
        guard !(t?.attached ?? []).isEmpty else { proxy.scrollTo(id, anchor: .top); return }
        proxy.scrollTo(Self.said(id), anchor: UnitPoint(x: 0.5, y: 0.1))
    }

    private func attach(_ k: AddKind?) {
        if let k { picking = k; return }
        if let p = Platform.pasteboardPicture { _ = addPhoto(p); return }
        guard let s = Platform.pasteboardString, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { trayProblem = "There\u{2019}s nothing to paste. Copy a picture, an email or some words first."; return }
        let d = GiveDraft.words(s)
        // An email goes as one thing; plain words go where words are typed.
        if d.email != nil || s.count > 1500 { put(d) } else { draft = draft.isEmpty ? s : draft + "\n" + s }
    }

    private func put(_ d: GiveDraft) {
        guard tray.count < TurnAttachment.most else { trayProblem = "\(TurnAttachment.most) at a time is the most."; return }
        if today != nil { writing = true }
        withAnimation(still ? nil : .snappy) { tray.append(d) }
    }
    private func addPhoto(_ data: Data) -> Bool {
        guard let jpeg = PhotoStore.scaledJPEG(data) else { return false }
        var d = GiveDraft()
        d.photos = [jpeg]
        picking = nil
        put(d)
        return true
    }
    private func addFile(_ name: String, _ type: String, _ data: Data) -> Bool {
        guard let got = Give.draft(name, type, data) else { return false }
        picking = nil
        if let p = got.problem { trayProblem = p } else { put(got.draft); if let c = got.draft.cut { trayProblem = c } }
        return true
    }
    private func dropped(_ providers: [NSItemProvider]) -> Bool {
        let known = providers.compactMap { p in GiveHost.types.first { p.hasItemConformingToTypeIdentifier($0.identifier) }.map { (p, $0) } }
        guard !known.isEmpty else { return false }
        Task { @MainActor in
            for (p, type) in known.prefix(TurnAttachment.most) {
                guard let d = await GiveHost.load(p, type) else { trayProblem = GiveHost.cant; continue }
                if let why = d.problem { trayProblem = why } else { put(d.draft) }
            }
        }
        return true
    }

    /// The conversation is a sheet on iPhone, and nothing can open over it from the page under it: it closes first.
    private func fromPage(_ go: @escaping () -> Void) {
        guard one, !page, !beside else { go(); return }
        AskAnywhere.shared.putDown(store)
        Task { try? await Task.sleep(nanoseconds: 600_000_000); go() }
    }
    private func keepKind(_ k: AddKind?, _ a: AskAbout) { fromPage { Give.shared.start(k, about: a) } }

    /// Read and checked like anything else given: nothing on it joins a project without that.
    private func keepIt(_ list: [TurnAttachment], _ t: Discussion.Turn) -> some View {
        let project: String? = { if case .project(let p) = DiscussionScope(raw: t.aboutScope ?? "all") { return p } else { return nil } }()
        return VStack(alignment: .leading, spacing: 4) {
            Button(project.map { "Keep what\u{2019}s in it with \($0)" } ?? "Keep what\u{2019}s in it") {
                guard let d = TalkFiles.draft(list, project: project) else { trayProblem = "It\u{2019}s still coming from iCloud. Try again in a moment."; return }
                fromPage { Give.shared.draft = d }
            }
            .buttonStyle(SmallButtonStyle(primary: false))
            Text("You check it first, like anything you give me.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    // MARK: Pieces

    @ViewBuilder private var turnList: some View {
        if one {
            let all = shown, from = max(0, all.count - most), first = from, device = Platform.deviceWord
            if from > 0 {
                Button(under == nil ? "Show earlier" : "Earlier, \(from) \u{203A}") { most += under == nil ? 20 : 10 }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(maxWidth: .infinity, minHeight: 44)
            }
            ForEach(Array(all.enumerated()).dropFirst(from), id: \.element.id) { n, p in
                VStack(alignment: .leading, spacing: 8) {
                    if let from = moved[p.id], let t = p.subject, n == 0 || n == first || all[n - 1].subject?.key != t.key { subjectLine(t, was: from, p.id) }
                    else if let m = OneTalk.mark(p, after: n > from ? all[n - 1] : nil, on: device) { Text(store.named(m)).sectionLabel().padding(.top, n > from ? 10 : 0) }
                    turnView(p.turn, before: nil)
                    // Asked here, but about one project: it's in that project's conversation too.
                    if under != nil, p.subject.map({ !$0.key.hasPrefix("project:") }) ?? true, let n = OneTalk.also(p.turn, store.projects.map(\.name)) { WordButton("Also in \(n)\u{2019}s conversation \u{203A}", quiet: true) { AskAnywhere.shared.go = .project(n) } }
                }
                .modifier(AskStage(on: p.id == stage, height: room + AttachedRow.height(p.turn.attached ?? [])))
                .id(p.id)
            }
        } else {
            ForEach(Array(discussion.turns.enumerated()), id: \.element.id) { n, turn in
                turnView(turn, before: n > 0 ? discussion.turns[n - 1] : nil)
                    .modifier(AskStage(on: turn.id == stage, height: room))
                    .id(turn.id)
            }
        }
        if !since.isEmpty {
            DeskCard(title: "SINCE YOU LAST ASKED") { ForEach(since, id: \.self) { Text($0).font(Theme.callout).foregroundStyle(Theme.ink) } }
        }
    }


    /// Always at the top, however far down the conversation is (0.41). Closing keeps it: it opens again where it was left, on any device (0.75).
    private var closeRow: some View {
        HStack(spacing: 0) {
            Text(panelName).font(Theme.heading()).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            Button { AskAnywhere.shared.putDown(store) } label: { Image(systemName: "xmark").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close").accessibilityHint("It opens again where you left it").help("Close. It opens again where you left it")
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.top, beside ? 4 : 18)
        .background { (beside ? Theme.surface : Theme.ground).ignoresSafeArea(edges: .top) }
    }

    /// Everything, or only what was said about one thing.
    @ViewBuilder private var subjectRow: some View {
        let names = OneTalk.subjects(parts, here: anywhere?.subject)
        if !names.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    subjectChip("Everything", nil)
                    ForEach(names, id: \.key) { s in subjectChip(s.title, s.key) }
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 4)
            .background(beside ? Theme.surface : Theme.ground)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }

    private func subjectChip(_ title: String, _ key: String?) -> some View {
        let on = only == key
        return Button { only = key; most = 10 } label: {
            Text(title).font(Theme.Pic.subStrong).lineLimit(1).foregroundStyle(on ? Theme.ground : Theme.ink).padding(.horizontal, 14).frame(minHeight: 34)
                .background(Capsule().fill(on ? Theme.ink : Theme.surfaceRaised)).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(key == nil ? "Shows the whole conversation" : "Shows only what was said about it")
    }

    /// What changed on the page's project since it was last asked about (0.22).
    private func sinceAsked() {
        guard since.isEmpty, case .project(let p)? = anywhere?.scope, let key = anywhere?.subject?.key, let last = parts.last(where: { $0.subject?.key == key }), let page = store.project(named: p) else { return }
        since = SinceAsked.lines(page, since: last.turn.askedAt)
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
                    showing = before.id
                }
            }
            if today != nil, let from = moved[t.id], let s = t.subject(in: discussion.scope) { subjectLine(s, was: from, t.id) }
            if let list = t.attached, !list.isEmpty { AttachedRow(list: list) }
            QuestionBubble(text: t.question).id(Self.said(t.id))
            // Said when it changes: what the question looked at.
            if let s = t.scopeWords, let last = before?.scopeWords, s != last {
                Text(s).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let a = t.answer {
                VStack(alignment: .leading, spacing: 12) {
                    AnswerText(a)
                    if let list = maybes[t.id] { MaybeCards(list: list, pick: { meant($0, t) }, none: { maybes[t.id] = nil; draft = ""; typing = true }) }
                    else if let r = t.subject(in: discussion.scope)?.thing, r.name != anywhere?.subject?.key, r.name != today?.key, let n = store.top(r) { WordButton("Open \(n.name) \u{203A}") { AskAnywhere.shared.go = r.isJira ? .jiraItem(r.id) : .thing(r.kind, r.id) } }
                    if let c = t.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: { store.keepChange($0); answeredHere = true }, onEdit: { showing = t.id }) }
                    if let action = t.action { actionRow(action, turn: t) }
                    if let list = t.attached, !list.isEmpty, today != nil || one { keepIt(list, t) }
                    ForEach(Array(t.allDrafts.enumerated()), id: \.offset) { k, d in MessageCard(draft: d, busy: busy, folded: t.allDrafts.count > 1, matter: t.aboutKey, sent: { opened(t.id, k) }) }
                    ThumbBar(kind: "answer", target: t.id.uuidString, text: a, project: { if case .project(let p) = scope { return p } else { return nil } }(),
                             meetingID: { if case .meeting(let id) = scope { return id } else { return nil } }(), fix: busy ? nil : { send($0) }, before: AnyView(turnMenu(t)))
                }
                if let f = t.followUps, !f.isEmpty, maybes[t.id] == nil, t.id == discussion.turns.last?.id {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ASK NEXT").sectionLabel()
                        ForEach(f, id: \.self) { q in chip(q) { send(q) } }
                    }
                }
            } else if let e = t.error {
                VStack(alignment: .leading, spacing: 8) {
                    Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    if isHere(t) { Button("Try again") { retry(t) }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44) }
                }
            } else if let p = AskProgress.going[t.id] {
                AskWorking(progress: p)
                if inPage { WordButton("Stop") { stop() } }
            } else if !isHere(t) {
                Text("No answer came.").foregroundStyle(Theme.inkSecondary)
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
            // Told to tell someone: the words are written, and Teams or Mail opens from here (0.75).
            if let who = named(in: action).first {
                Button("Message \(MeetingBrief.first(who))") { message(who, action, turn) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(busy).accessibilityHint("Teams or Mail, with the words filled in. You press Send.")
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

    private func named(in action: String) -> [String] {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: action)
        t.answer = nil
        return mentioned(t)
    }
    /// Its own words when it says what to ask; else Jonas writes them.
    private func message(_ who: String, _ action: String, _ turn: Discussion.Turn) {
        if let t = Tell.asking(action, who: who, project: turn.aboutTitle ?? "", due: nil) { UndoCenter.shared.telling = t } else { send("Write a Teams message to \(who) for this: \(action)") }
    }

    /// The message was opened in Teams or Mail.
    private func opened(_ id: UUID, _ k: Int = 0) {
        func mark(_ t: inout Discussion.Turn) { if k == 0 { t.draft?.openedAt = Date() } else if t.moreDrafts?.indices.contains(k - 1) == true { t.moreDrafts?[k - 1].openedAt = Date() } }
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }) else {
            // Said on another day.
            guard let p = parts.first(where: { $0.id == id }), var d = store.discussions.first(where: { $0.id == p.from }), let at = d.turns.firstIndex(where: { $0.id == id }) else { return }
            mark(&d.turns[at])
            store.saveDiscussion(d)
            return
        }
        mark(&discussion.turns[i])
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
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && tray.isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            if one, under == nil, !a.isEverything, !(empty && busy) { aboutLine(a) }
            VStack(alignment: .leading, spacing: 0) {
            if !tray.isEmpty { AttachTray(tray: $tray) }
            HStack(spacing: 10) {
            if today != nil || one { GivePlus(about: a, attach: attach, keep: { keepKind($0, a) }, talk: talk).padding(.leading, 4) } else { Pic(.find, 20, color: Theme.inkSecondary).padding(.leading, 18) }
            let hint = one && under == nil && !busy && quote == nil ? "Reply, or ask me anything" : busy ? "You can ask the next one" : inPage && quote == nil ? (shown.isEmpty || today != nil ? a.field : "Reply or ask") : quote != nil ? "Ask about this" : a.isEverything ? "Ask anything" : "Ask about \(a.title)"
            TextField(hint, text: $draft, prompt: Text(hint).foregroundStyle(Theme.inkSecondary), axis: .vertical)
                .textFieldStyle(.plain).font(Theme.Pic.plain).lineLimit(1...10).focused($typing).submitLabel(.send).returnSends($draft) { send(draft) }.padding(.vertical, 14)
            // No microphone here (0.82, drawing 103). While it listens by itself, the way to send what was said.
            if voice.isHearing, voice.latched { TalkButton(voice: voice, terms: heardTerms, send: spoke) } else if !(empty && !busy) {
                SendOrStop(busy: busy, empty: empty, label: discussion.turns.isEmpty ? "Ask" : "Ask follow-up", send: { send(draft) }, stop: stop).scaleEffect(0.86).padding(.trailing, 2)
            }
            }
            }
        // As tall as its words: the + fills whatever height it's given, and took the whole page (0.67).
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 54)
        .overlay { if empty, !typing, !busy, !voice.latched { HoldBox(voice: voice, terms: heardTerms, tap: { typing = true }, send: spoke).padding(.leading, 50) } }
        .background(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, inPage ? 10 : 22)
        .frame(maxWidth: today?.side == nil ? .infinity : 760).frame(maxWidth: .infinity)
    }

    /// What the next question is taken as being about, and the way to take that off.
    private func aboutLine(_ a: AskAbout) -> some View {
        HStack(spacing: 4) {
            Text(store.named("You\u{2019}re on \(a.title), so I\u{2019}ll take it as about \(a.short ?? a.title)")).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            Spacer(minLength: 0)
            if !page { Button("Not this") { AskAnywhere.shared.everything(store) }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minWidth: 44, minHeight: 32).disabled(busy).accessibilityHint("Asks about everything instead") }
        }
        .padding(.leading, 8)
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

    /// The + menu's "Talk to Jonas" is the call (0.84).
    private func talk() { closeBox(); JonasCall.shared.start(store) }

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
        send(said, spoken: !voice.wasHeld)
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

    private func send(_ text: String, spoken: Bool = false, about thing: ThingRef? = nil) {
        var q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty, !tray.isEmpty, !busy { q = tray.count == 1 ? "What does this tell us?" : "What do these tell us?" }
        guard !q.isEmpty else { return }
        // Kept first: a message never goes without what was put with it.
        var sent: [TurnAttachment] = []
        if !busy, !tray.isEmpty {
            guard let kept = TalkFiles.keep(tray) else { trayProblem = "That couldn\u{2019}t be kept on this \(Platform.deviceWord), so nothing was sent. Is there room left?"; return }
            sent = kept
            tray = []
        }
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
        // 4 in the morning passed with it open: the new day's part starts here.
        if one, discussion.id != TodayThread.id() { discussion = store.discussions.first { $0.id == TodayThread.id() } ?? Discussion(id: TodayThread.id()) }
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, scopeWords: one ? nil : scope.words(store.keptMeetings))
        if let a = anywhere {
            turn.device = Platform.deviceWord
            if let today, !today.key.isEmpty {
                turn.aboutKey = today.key; turn.aboutTitle = today.title
                if let m = store.matter(today.key), !m.project.isEmpty { turn.aboutScope = DiscussionScope.project(m.project).raw }
            } else if let s = a.subject {
                turn.aboutKey = s.key; turn.aboutTitle = s.title
                turn.aboutScope = a.scope == .all ? nil : a.scope.raw
            }
            // Asked while another subject was shown: the answer has to be in sight.
            if under == nil, only != nil, only != turn.subject(in: "all")?.key { only = nil }
        }
        if !sent.isEmpty { turn.attached = sent }
        discussion.turns.append(turn)
        if let thing { picked[turn.id] = thing; follows(thing, discussion.turns.count - 1) }
        // The question goes to the top everywhere, Today too (0.78).
        if let today { TodayThread.tag(turn.id, key: today.key, title: today.title); AskAnywhere.shared.unsent = "" }
        stage = turn.id
        if under != nil { most += 1 }
        asked += 1
        discussion.updatedAt = Date()
        since = []
        if one { store.used(Feature.thread.rawValue) }
        store.saveDiscussion(discussion)
        // What was confirmed or undone since goes with the question.
        if let d = store.discussions.first(where: { $0.id == discussion.id }) { discussion = d }
        run(turn.id, spoken: spoken)
    }

    /// "Is this what you're talking about?" Yes: the same question, about that.
    private func meant(_ r: ThingRef, _ t: Discussion.Turn) {
        guard let n = store.thingName(r), !busy else { return }
        maybes[t.id] = nil
        send("It\u{2019}s about \u{201C}\(n.title)\u{201D}", about: r)
    }

    /// The answer was about one thing: the conversation goes by its name from here, and that thing's page has it too.
    private func follows(_ r: ThingRef, _ j: Int) {
        guard anywhere != nil, let s = store.subject(r) else { return }
        let t = discussion.turns[j], was = t.subject(in: discussion.scope)
        guard was?.key != s.key, t.aboutKey.flatMap({ OneTalk.Subject.fromToday($0) }) != s.key else { return }
        moved[t.id] = .some(was)
        discussion.turns[j].aboutKey = s.key
        discussion.turns[j].aboutTitle = s.title
        discussion.turns[j].aboutScope = store.top(r).flatMap { $0.project.isEmpty ? nil : DiscussionScope.project($0.project).raw }
    }

    private func changeBack(_ id: UUID) {
        guard let j = discussion.turns.firstIndex(where: { $0.id == id }), let was = moved[id] else { return }
        moved[id] = nil
        let a = anywhere?.subject
        discussion.turns[j].aboutKey = was?.key ?? a?.key
        discussion.turns[j].aboutTitle = was?.title ?? a?.title
        discussion.turns[j].aboutScope = anywhere.flatMap { $0.scope == .all ? nil : $0.scope.raw }
        store.saveDiscussion(discussion)
        gather()
    }

    /// Where the subject changed (drawing 105).
    private func subjectLine(_ s: OneTalk.Subject, was: OneTalk.Subject?, _ id: UUID) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 10) {
                Rectangle().fill(Theme.outline).frame(height: 1)
                Text(store.named(s.title)).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                Rectangle().fill(Theme.outline).frame(height: 1)
            }
            WordButton((was ?? anywhere?.subject).map { "Still about \($0.title)? Change it back" } ?? "Not about that? Change it back", quiet: true) { changeBack(id) }
        }
        .padding(.top, 8)
    }

    private func retry(_ t: Discussion.Turn) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == t.id }) else { return }
        guard !busy else { return }
        discussion.turns[i].error = nil
        stopped.remove(t.id)
        stage = t.id
        asked += 1
        run(t.id)
    }

    private func run(_ id: UUID, spoken: Bool = false) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }) else { return }
        let q = discussion.turns[i].question
        // From any day, so it goes on where it was left (0.75).
        let earlier = anywhere == nil ? Array(discussion.turns[..<i]) : Array(OneTalk.parts(store.discussions, today: discussion).filter { $0.always && $0.turn.askedAt < discussion.turns[i].askedAt && $0.id != id }.map(\.turn).suffix(24))
        let about: DiscussionScope? = anywhere == nil ? nil : DiscussionScope(raw: discussion.turns[i].aboutScope ?? "all")
        if Demo.isOn, Demo.screen.hasPrefix("asking") || !Demo.answering.isEmpty { demoAnswer(id); return }
        // A spoken answer uses the quicker model, so it starts sooner.
        guard let client = ClaudeClient.current(deep: !spoken) else {
            discussion.turns[i].error = ClaudeError.noKey.userMessage
            store.saveDiscussion(discussion)
            return
        }
        guard !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !inScope.isEmpty || !(discussion.turns[i].attached ?? []).isEmpty else {
            discussion.turns[i].error = inScope.isEmpty ? "No meetings to look at here. Try All meetings." : "Nothing to ask."
            store.saveDiscussion(discussion)
            return
        }
        working = true
        let voice = self.voice
        let aloud: Int? = spoken ? voice.startReply() : nil
        let attached = discussion.turns[i].attached ?? [], chosen = picked[id]
        let progress = TurnAttachment.reading(attached).map { AskProgress(id, now: $0) } ?? AskProgress(id)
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
                reply = try await AppLookup.answer(question: q, earlier: earlier, scope: about == nil ? scope : .all, store: store, client: client, about: about, attached: attached, viewing: (chosen.map { store.thingWords($0) } ?? AskAnywhere.shared.viewing(anywhere)).map { store.shortNames($0) }, spoken: spoken,
                                                   onText: heard, onLooked: { progress.looked($0) })
            } catch { failure = ClaudeClient.message(for: error) }
            // Stopped, or asked again meanwhile: this one is over.
            guard progress.isGoing else { return }
            progress.finish()
            if let j = discussion.turns.firstIndex(where: { $0.id == id }) {
                if let whole = reply {
                    let said = TalkItem.read(whole), could = said.maybe.compactMap { store.thing($0) }, reply = said.text
                    if !could.isEmpty {
                        // Asked before it's answered: which one.
                        maybes[id] = could
                        discussion.turns[j].answer = could.count == 1 ? "Is this what you\u{2019}re talking about?" : "Which one?"
                        // Kept as words too, so they can still be picked after the app was closed.
                        discussion.turns[j].followUps = could.compactMap { store.thingName($0).map { "It\u{2019}s about \u{201C}\($0.title)\u{201D}" } }
                        store.saveDiscussion(discussion)
                        if let aloud { voice.finish(aloud, extra: could.count == 1 ? "Do you mean \(store.thingName(could[0])?.title ?? "this")?" : "Which one do you mean?") }
                        if aloud == nil { Platform.announce("Which one do you mean?") }
                        working = false
                        askQueued()
                        return
                    }
                    if let r = said.item.flatMap({ store.thing($0) }) { follows(r, j) }
                    let r = ChatProposal.read(reply, in: store.chatRecords(addTo: meetingForAction()?.id), receipt: discussion.turns.prefix(j).suffix(2).contains { ($0.changes ?? []).contains { store.chatChange($0).state == "done" } })
                    let m = ActionChatReply.parseAll(r.text)
                    let p = DiscussionReply.parse(m.answer)
                    discussion.turns[j].answer = p.answer
                    // Names go to the AI short; the messages get the full names back.
                    let messages = m.drafts.map { d -> MailDraft in var d = d; d.to = d.to.map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 }; return d }
                    discussion.turns[j].draft = messages.first
                    discussion.turns[j].moreDrafts = messages.count > 1 ? Array(messages.dropFirst()) : nil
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
        if Demo.screen == "asking" || Demo.answering == "working" { return }
        if Demo.screen == "asking-answer" { p.hear(String(Demo.askingReply.prefix(230))); return }
        p.finish()
        // The pictures of a subject that changes, and of "Is this what you're talking about?" (0.83).
        if ["item", "maybe", "which"].contains(Demo.answering), let j = discussion.turns.firstIndex(where: { $0.id == id }) {
            let risks = (store.project(named: "Orion")?.open(.risk) ?? []).prefix(2).map { ThingRef.line($0.id) }
            guard let one = risks.first else { return }
            if Demo.answering == "item" { discussion.turns[j].answer = "Nobody has it yet. Ravi raised it on Monday, and he is the one who could say how likely it is."; follows(one, j) }
            else { let could = Demo.answering == "maybe" ? [one] : Array(risks); maybes[id] = could; discussion.turns[j].answer = could.count == 1 ? "Is this what you\u{2019}re talking about?" : "Which one?" }
            store.saveDiscussion(discussion)
            return
        }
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

/// The one conversation as a page of its own (0.75): from Find or ask, a project's page, or a question asked somewhere that leads here.
struct OneTalkPage: View {
    var start = ""
    let about: AskAbout
    var only = false
    @EnvironmentObject private var store: MeetingStore
    @State private var id = TodayThread.id()

    var body: some View {
        DiscussionView(anywhere: about, page: true, only: only, start: start, discussion: store.discussions.first { $0.id == id } ?? Discussion(id: id))
    }
}

/// Ask from Home or a project shelf: a new discussion. "About COMET: …" scopes it to that project.
struct AskView: View {
    let initialQuestion: String
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let names = store.projects.map(\.name) + Set(store.keptMeetings.flatMap(MeetingLibrary.projects(of:))).sorted()
        let s = DiscussionScope.from(question: initialQuestion, projects: names)
        OneTalkPage(start: s.question.isEmpty && initialQuestion.hasSuffix(": ") ? "" : s.question, about: AskAbout.scoped(s.scope, store))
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
