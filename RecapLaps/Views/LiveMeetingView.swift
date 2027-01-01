import SwiftUI

/// The live meeting, built to be glanced at: the brief on top (it never needs scrolling), the hearing box under it,
/// and one bar of buttons at the bottom. Everything else is in the ••• menu.
struct LiveMeetingView: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    @ObservedObject private var link = DeviceLink.shared
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var started = false
    @State private var confirmEnd = false
    /// The time End's Discard label was last worked out (0.8.1).
    @State private var discardTick = Date()
    @State private var showNote = false
    @FocusState private var noting: Bool
    @State private var noteText = ""
    @State private var showRename = false
    @State private var openTerm: BriefData.Term?
    @State private var showLink = false
    @State private var showQuestions = false
    @State private var showAsk = false
    @State private var askQuote: AskQuote?
    @State private var showCueSettings = false
    /// What the brief uses, who's talking, photos and files, and what's still open (0.31).
    @State private var showTools = false
    @State private var adding: AddKind?
    @State private var needsKey: KeyFor?
    /// Note this (0.53): the note is open here, an item is being named, the agenda is open.
    @State private var noteOpen = false
    @State private var namingItem = false
    @State private var itemText = ""
    @State private var showAgenda = false
    /// The ••• page (0.67), what's open in it, and on iPhone what comes after it.
    @State private var showMore = false
    @State private var morePage: MorePage?
    @State private var afterMore: (() -> Void)?
    @State private var moreBelow = false
    /// The wrap-up is open: in the brief's place on iPhone, beside the meeting on iPad and Mac (0.66).
    @State private var wrapOpen = false
    /// While holding Brief me and sliding up: which stop is chosen (0 = the newest), nil when not sliding (0.6).
    @State private var slideIndex: Int?
    @AppStorage("slideTipSeen") private var slideTipSeen = false
    /// The speak-up cue showing now (0.5).
    @State private var cue: Cue?
    @State private var lastNameCue = Date.distantPast
    @State private var nudgedFor: Date?

    enum Cue: Equatable {
        case name(String)
        case quiet(Int)
    }
    @State private var openTopic: TopicRef?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// iPad (wide) and Mac show the notes panel beside the meeting.
    private var wide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    private var allNotes: [String] { session.meeting.laps.flatMap { $0.notes ?? [] } + session.pendingNotes }
    /// Set when the meeting ends: the screen turns into its summary.
    @State private var endedID: UUID?
    @State private var showHeard = false
    /// How many briefs back from the newest the reader has swiped. 0 is the newest.
    @State private var back = 0
    @State private var snapBack: Task<Void, Never>?
    /// A brief came in while an earlier one was showing: "New brief" waits instead of jumping (0.9.2).
    @State private var newWaiting = false
    /// The width the live screen has: the timeline column shows only when there's room for it beside the brief
    /// and the notes (Fable 0.9.2 #5: a portrait iPad is regular width but too narrow for three columns).
    @State private var screenWidth: CGFloat = 0
    private var roomy: Bool { wide && screenWidth >= 1100 }
    @State private var drag: CGFloat = 0

    /// One brief on screen: a lap's own brief or a scoped one.
    struct Entry: Identifiable {
        let id: UUID
        let date: Date
        let label: String
        let from: Date
        let to: Date
        let data: BriefData?
        let error: String?
        let retry: () -> Void
        /// Set for a question the user asked (0.4).
        var question: String? = nil
        var pastTitles: [String]? = nil
        /// Changes the answer proposed (0.9.6).
        var changes: [ChatChange]? = nil
    }

    private var entries: [Entry] {
        let laps = session.meeting.laps
        let lapEntries = laps.map { lap in
            Entry(id: lap.id, date: lap.endedAt, label: "Just now", from: lap.startedAt, to: lap.endedAt,
                  data: lap.briefData ?? lap.brief.map(BriefJSON.fallback) ?? session.drafting[lap.id], error: lap.briefError,
                  retry: { session.brief(lapID: lap.id) })
        }
        let rebriefEntries = session.meeting.rebriefs.map { r in
            let first = laps.first { $0.number == r.fromLap }
            let last = laps.first { $0.number == r.toLap }
            return Entry(id: r.id, date: r.createdAt, label: r.label,
                         from: first?.startedAt ?? session.meeting.startedAt, to: last?.endedAt ?? r.createdAt,
                         data: r.briefData ?? r.text.map(BriefJSON.fallback) ?? session.drafting[r.id], error: r.error,
                         retry: { session.runRebrief(id: r.id) })
        }
        let askEntries = (session.meeting.liveAsks ?? []).map { a in
            Entry(id: a.id, date: a.askedAt, label: "You asked", from: session.meeting.startedAt, to: a.askedAt,
                  data: a.answer, error: a.error, retry: { session.runAsk(id: a.id) },
                  question: a.question, pastTitles: a.pastTitles, changes: a.changes)
        }
        return (lapEntries + rebriefEntries + askEntries).sorted { $0.date < $1.date }
    }

    /// The newest brief being written, if any.
    private var workingEntry: Entry? {
        guard let last = entries.last, session.working.contains(last.id) else { return nil }
        return last
    }

    /// Briefs that are finished (with content or an error), newest last.
    private var finished: [Entry] {
        entries.filter { session.drafting[$0.id] != nil || !session.working.contains($0.id) && ($0.data != nil || $0.error != nil) }
    }

    private var shown: Entry? {
        let f = finished
        guard !f.isEmpty else { return nil }
        return f[max(0, f.count - 1 - min(back, f.count - 1))]
    }

    var body: some View {
        if let id = endedID {
            AfterMeeting(meetingID: id) { dismiss() }.environmentObject(store)
        } else {
            liveBody
        }
    }

    private var liveBody: some View {
        HStack(alignment: .top, spacing: 34) {
            if roomy, showMore {
                more.frame(width: 320)
            } else if roomy {
                VStack(alignment: .leading, spacing: 18) {
                    if !items.isEmpty { AgendaColumn(items: items, current: session.meeting.currentItem?.id, pick: { session.setItem($0) }, open: { showAgenda = true }).frame(maxHeight: items.count > 6 ? 420 : nil).layoutPriority(1) }
                    SoFar(rows: timelineRows, selected: shown?.id, newWaiting: newWaiting, select: select, latest: showLatest)
                }
                .frame(width: 230)
            }
            VStack(alignment: .leading, spacing: wide ? 15 : 13) {
                topRow
                if wide, !roomy, showMore { more.layoutPriority(1) } else {
                if session.isUnnamed { NameItRow(started: session.meeting.startedAt, use: { session.use($0) }, other: { showRename = true }) }
                waveOrAway
                if !roomy, !items.isEmpty { ItemStrip(items: items, current: session.meeting.currentItem, pick: { session.setItem($0) }, name: { namingItem = true }, agenda: { showAgenda = true }) }
                if !wide, !noteOpen { PicSegments(choices: ["Brief", "Wrap-up"], picked: Binding(get: { wrapOpen ? "Wrap-up" : "Brief" }, set: { wrapOpen = $0 == "Wrap-up" })) }
                Group { if wrapOpen, !wide { WrapPanel(session: session).frame(maxHeight: .infinity, alignment: .top) } else { briefArea } }.layoutPriority(1)   // the brief takes every bit of spare height
                    // Over the end of the brief, so the brief never moves (0.58).
                    .overlay(alignment: .bottom) { if !wide { VoiceAsk(session: session) } }
                }
                undoBar
                controlBar
            }
            .frame(maxWidth: 640)
            if wide {
                VStack(alignment: .leading, spacing: 12) {
                    VoiceAsk(session: session)
                    if !noteOpen { PicSegments(choices: ["Still open", "Wrap-up"], picked: Binding(get: { wrapOpen ? "Wrap-up" : "Still open" }, set: { wrapOpen = $0 == "Wrap-up" })) }
                    // The notes stay under it, whatever is open above them (his call, 2026-12-30).
                    if wrapOpen, !noteOpen { WrapPanel(session: session).frame(maxHeight: .infinity, alignment: .top) } else if noteOpen { ScrollView { noteCard }.scrollBounceBehavior(.basedOnSize).layoutPriority(1) } else {
                        // Longer than the column, it scrolls: squeezed, the questions were drawn over each other (0.62.1).
                        ScrollView { VStack(alignment: .leading, spacing: 14) { openRows }.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize)
                    }
                    NotesHead { session.addPhoto($0) }
                    NotesPanel(notes: allNotes, add: { session.addNote($0) }, makeAction: { session.makeAction(fromNote: $0) }, made: session.madeActions(allNotes), titled: false).frame(minHeight: wrapOpen ? 170 : nil)
                }
                .frame(width: noteOpen || wrapOpen ? (roomy ? 340 : 310) : roomy ? 250 : 280)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: noteOpen)
        .sheet(isPresented: Binding(get: { noteOpen && !wide }, set: { if !$0 { noteOpen = false } })) { ItemNoteSheet { noteCard } }
        .sheet(isPresented: $showAgenda) { AgendaSheet(title: session.meeting.title, when: "", items: items, save: { session.setAgenda($0) }).sheetStyle() }
        .namingItem($namingItem, $itemText) { session.setItem(named: $0) }
        .overlay(alignment: .top) { if let cue { cueBanner(cue).frame(maxWidth: 640).transition(.move(edge: .top).combined(with: .opacity)) } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: cue)
        .padding(.horizontal, wide ? 44 : 18)
        .padding(.top, wide ? 32 : 12)
        .padding(.bottom, wide ? 24 : 8)
        .frame(maxWidth: wide ? 1300 : 640)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .overlay {
            if slideIndex != nil { Theme.scrim.ignoresSafeArea().allowsHitTesting(false) }
        }
        .overlay(alignment: .bottom) { slideList.allowsHitTesting(false) }
        .animation(.easeOut(duration: 0.15), value: slideIndex == nil)
        .screenBackground()
        // Always dark: a quiet screen in a meeting, as drawn (0.31).
        .environment(\.colorScheme, .dark)
        .fileDrop { session.addFile(name: $0, type: $1, data: $2) }
        .sensoryFeedback(.success, trigger: finished.count)

        .sheet(isPresented: Binding(get: { showMore && !wide }, set: { if !$0 { closeMore() } }), onDismiss: { let go = afterMore; afterMore = nil; go?() }) {
            more.padding(.horizontal, 20).padding(.top, 24).presentationDetents([.fraction(0.82), .large]).sheetStyle()
        }
        .sheet(isPresented: $showTools) { MeetingTools(session: session, transcriber: transcriber).environmentObject(store).sheetStyle() }
        .adding($adding, photo: { session.addPhoto($0) }, file: { session.addFile(name: $0, type: $1, data: $2) })
        .sheet(item: $needsKey) { k in KeySheet(then: k.id == "ask" ? "ask" : k.id == "note" ? "write the note" : "brief me") { keyAdded(k) }.sheetStyle() }
        .sheet(isPresented: $showNote) { noteSheet.sheetStyle() }
        .sheet(item: $openTerm) { t in TermSheet(term: t).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showLink) { ShowOnDeviceSheet().sheetStyle() }
        .sheet(isPresented: $showQuestions) { QuestionsView(session: session).sheetStyle() }
        .sheet(isPresented: $showCueSettings) { CueSettingsSheet().sheetStyle() }
        // Ended on the user's other device: that one shows what changed, this one goes back to Today.
        .onChange(of: session.endedElsewhere, initial: true) { _, on in if on { dismiss() } }
        .onChange(of: session.nameCue) { _, c in
            guard let c else { return }
            lastNameCue = c.at
            cue = .name(c.quote)
            Platform.announce("Your name was just said.")
            TubeDrums.play(.name)
        }
        .task(id: started) {
            // Every 30 seconds: the quiet nudge and, if turned on, automatic briefs (0.5).
            while started, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                checkQuiet()
                session.keepWrapCurrent()
            }
        }
        // The quiet nudge goes away as soon as the user briefs, asks or looks at a brief.
        .onChange(of: session.working.count) { was, n in
            if n > 0 { clearQuietCue() }
            // Brief me shows the brief; the wrap-up goes on building.
            if n > was, !wide { wrapOpen = false }
        }
        .onChange(of: session.lastBriefAt) { _, _ in clearQuietCue() }
        .onChange(of: back) { _, _ in clearQuietCue() }
        .sheet(isPresented: $showAsk) { AskSheet(session: session, quote: askQuote) { showLatest() }.sheetStyle() }
        .onChange(of: showAsk) { _, on in if !on { askQuote = nil } }
        // Words selected in a brief are asked about in this meeting's own Ask (0.28).
        .environment(\.askSelected, { words in askQuote = AskQuote(words, from: "this meeting"); askNow() })
        .sheet(item: $openTopic) { t in TopicThreadView(meeting: session.meeting, topic: t.name).sheetStyle() }
        .sheet(isPresented: $showRename) { MeetingNameSheet(title: session.meeting.title, started: session.meeting.startedAt, use: { session.use($0) }, rename: { session.rename($0) }).sheetStyle() }
        .sheet(isPresented: $showHeard) { heardSheet.sheetStyle() }
        .alert("Jonas", isPresented: noticeShown) {
            Button("OK") { session.notice = nil }
        } message: {
            Text(session.notice ?? "")
        }
        .task {
            guard !started else { return }
            started = await session.start()
            if Demo.isOn {
                switch Demo.screen {
                case "questions": showQuestions = true
                case "p-more": showMore = true
                case "ask": showAsk = true
                case "topic": openTopic = TopicRef(name: "Database cutover")
                case "p-note-open", "p-note-standup": noteOpen = true
                case "p-note-after": endedID = session.meeting.id
                case "summary", "p-on-mac": endedID = Demo.pastID
                default: break
                }
            }
        }
        .onChange(of: finished.count) { old, new in
            // Reading an earlier brief: stay on it and offer the new one (0.9.2).
            if back > 0, new > old { back += new - old; newWaiting = true } else { back = 0; newWaiting = false }
            cue = nil
            if new > old, session.wrapWanted { Task { await session.updateWrap() } }
            if new > old { Platform.announce("New brief.") }
        }
    }

    // MARK: Note this (0.53)

    private var items: [MeetingItem] { session.meeting.items ?? [] }

    private func noteThis() {
        if keyMissing { needsKey = .note; return }
        noteOpen = true
        session.noteThis()
    }

    private var noteCard: some View {
        NoteCard(item: items.first { $0.id == session.noteOn }, items: items, meeting: session.meeting.title, day: session.meeting.startedAt, writing: session.noteWriting, problem: session.noteProblem,
                 doing: NoteDoing(set: { session.setNote($0, $1) }, another: { session.noteThis(another: $0) }, move: { session.moveNote($0, to: $1) },
                                  ask: { session.addNote(NotesPanel.stamped("Ask: " + $0)) }, retry: { session.noteThis() }),
                 column: wide, close: { noteOpen = false })
    }

    // MARK: Top row

    /// Under the meeting's name: how long it's been, or which part an earlier brief covers.
    private func under(_ now: Date) -> String {
        if workingEntry != nil { return "Writing a brief" }
        if back > 0, let e = shown { return "\(Self.clock(e.from)) to \(Self.clock(e.to))" }
        let m = Int(now.timeIntervalSince(session.meeting.startedAt) / 60)
        let long = m < 1 ? "Just started" : m == 1 ? "1 minute" : "\(m) minutes"
        return link.role == .hosting && !link.connectedNames.isEmpty ? "\(long). On your \(NextStep.list(Array(Set(link.connectedNames)).sorted())) too" : long
    }

    /// Something in the menu wants an answer: a voice with no name yet, or a guess at the project.
    private var asking: Bool { session.unnamedVoice != nil || session.suggestedProject != nil }

    /// Photos and files that go with the next brief.
    private var waitingToGo: Int { session.pendingPhotos.count + (session.meeting.files ?? []).filter { $0.seen != true }.count }

    // MARK: The ••• page (0.67)

    /// iPhone: this page goes first, then the next one comes. iPad and Mac: it stays beside.
    private func then(_ go: @escaping () -> Void) { if wide { go() } else { afterMore = go; showMore = false } }
    private func closeMore() { showMore = false; morePage = nil }

    private var more: some View {
        let m = session.meeting, data = shown?.data, open = session.stillOpen.filter { !session.isAnswered($0) }.count
        let asks = MeetingTopics.questions(m).flatMap(\.questions).filter { $0.answeredAt == nil && !$0.asked }.count + session.projectGaps.flatMap(\.gaps).filter { !(m.askedQuestions ?? []).contains($0) }.count
        let heard = !m.laps.isEmpty || !session.currentLapText.isEmpty
        var tiles: [MoreTile] = []
        if PhotoButton.hasCamera { tiles.append(.init(title: "Photo", symbol: "camera") { then { adding = .camera } }) }
        tiles.append(.init(title: PhotoButton.hasCamera ? "File" : "Photo or file", symbol: "paperclip", count: waitingToGo) { morePage = .add })
        tiles.append(.init(title: session.unnamedVoice == nil ? "Who\u{2019}s talking" : "Who is this?", symbol: "person.wave.2", flagged: session.unnamedVoice != nil) { morePage = .talking })
        tiles.append(.init(title: "Other device", symbol: "ipad.and.iphone") { then { DeviceLink.shared.host(session); showLink = true } })
        let now = items.firstIndex { $0.id == m.currentItem?.id }
        let about: [MoreRow] = [
            .init(title: "Name", value: session.isUnnamed ? "Add a name" : m.title) { then { showRename = true } },
            .init(title: "Project", value: session.suggestedProject.map { "Is this \($0)?" } ?? session.focusProject ?? (session.coversAll ? MeetingFocus.allProjects : "Choose one"), flagged: session.suggestedProject != nil) { morePage = .project },
            .init(title: "Agenda", value: items.isEmpty ? "Add one" : now.map { "\($0 + 1) of \(items.count)" } ?? "\(items.count) items") { then { showAgenda = true } },
        ]
        var catchUp: [MoreCell] = [], say: [MoreCell] = []
        if !session.stops.isEmpty { catchUp.append(.init(title: "Go back further") { morePage = .back }) }
        if finished.count > 1 { catchUp.append(.init(title: "Earlier briefs", count: finished.count - 1) { morePage = .earlier }) }
        if let t = data?.topics, !t.isEmpty { catchUp.append(.init(title: "Topics", count: t.count) { morePage = .topics }) }
        if heard { catchUp.append(.init(title: "Every word") { morePage = .words }) }
        if open > 0 { say.append(.init(title: "Still open", count: open) { morePage = .open }) }
        if asks > 0 || !MeetingTopics.questions(m).isEmpty || !session.projectGaps.isEmpty { say.append(.init(title: "My questions", count: asks) { morePage = .questions }) }
        if let s = data?.toSay, !s.isEmpty { say.append(.init(title: "Save for later", count: s.count) { morePage = .later }) }
        say.append(.init(title: "When to tap me") { morePage = .cue })
        return MorePanel(title: session.isUnnamed ? "Meeting" : m.title, under: under(Date()) + (session.isListening ? ". Still recording" : ""), tiles: tiles, about: about,
                         groups: [.init(title: "CATCH UP", cells: catchUp), .init(title: "FOR YOU TO SAY OR ASK", cells: say)], page: $morePage, close: closeMore) { p in morePageView(p) }
    }

    @ViewBuilder private func morePageView(_ p: MorePage) -> some View {
        switch p {
        case .add:
            MoreList(intro: waitingToGo == 0 ? "They go with the next brief." : waitingToGo == 1 ? "1 is waiting for the next brief." : "\(waitingToGo) are waiting for the next brief.", lines: [
                .init(id: "photo", title: "Choose a photo") { then { adding = .photo } },
                .init(id: "file", title: "Choose a file", detail: "A PDF, picture or plain text") { then { adding = .file } },
            ])
        case .talking: ScrollView { TalkingPart(session: session, transcriber: transcriber) }.scrollBounceBehavior(.basedOnSize)
        case .project: FocusPage(session: session)
        case .back: MoreList(intro: "Brief me on everything since:", lines: session.stops.map { stop in .init(id: "\(stop.id)", title: stopTitle(stop)) { closeMore(); briefMe(from: stop) } })
        case .earlier:
            MoreList(lines: finished.reversed().map { e in .init(id: e.id.uuidString, title: e.question ?? e.data?.headline ?? "Brief", detail: Self.clock(e.date) + (e.question == nil ? "" : ", you asked"), on: e.id == shown?.id) { select(e.id); if !wide { closeMore() } } })
        case .topics: MoreList(lines: (shown?.data?.topics ?? []).map { t in .init(id: t, title: t) { then { openTopic = TopicRef(name: t) } } })
        case .words:
            EveryWord(since: session.currentLapText, draft: transcriber.draft, engine: transcriber.isRunning ? transcriber.engineLabel : "") { ThreadView(session: session, transcriber: transcriber, bare: true).environmentObject(store) }
        case .open: ScrollView { StillOpenList(session: session) }.scrollBounceBehavior(.basedOnSize)
        case .questions: QuestionsView(session: session, bare: true)
        case .later: MoreList(intro: "Kept for the next time this project meets.", lines: (shown?.data?.toSay ?? []).map { v in .init(id: v, title: v, on: session.meeting.savedForLater?.contains(v) == true) { session.toggleSaved(v) } })
        case .cue: CueSettingsForm()
        case .wrap: EmptyView()
        }
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            LiveTitle(title: session.meeting.title, tap: { showRename = true }) {
                TimelineView(.periodic(from: .now, by: 20)) { ctx in Text(under(ctx.date)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
            }
            if back > 0 { Button(newWaiting ? "New brief" : "Latest") { showLatest() }.buttonStyle(SmallButtonStyle(primary: newWaiting, compact: true)).fixedSize() }
            // One tap to a note on iPhone (0.33): it was inside the menu.
            if !wide {
                Button { noteText = ""; showNote = true } label: {
                    Image(systemName: "square.and.pencil").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Add a note")
            }
            Button { morePage = nil; showMore.toggle() } label: {
                Image(systemName: "ellipsis").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 41)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(showMore ? Theme.selected : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                    .overlay(alignment: .topTrailing) { if asking { Circle().fill(Theme.pink).frame(width: 12, height: 12).offset(x: 3, y: -3) } }
                    .contentShape(Rectangle().inset(by: -3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(asking ? "More. Something here has a question for you" : "More")
            // End sits in plain sight (0.7): quiet warning text, and it still asks first.
            // For the first 30 seconds it reads Discard instead: one tap, nothing kept (0.8.1, mistaken starts).
            // No once-a-second timer around End (Fable review #8): the label is redrawn when the session changes,
            // and once more when the 30 seconds are up (discardTick). The tap checks again at the moment of the tap.
            let discard = session.inDiscardWindow(now: discardTick)
            Button {
                if session.inDiscardWindow() {
                    // The screen goes at the tap (0.72): there's nothing to wait for in a recording that's thrown away.
                    dismiss()
                    Task { await session.discard() }
                } else if session.isListening { confirmEnd = true } else { dismiss() }
            } label: {
                Text(discard ? "Discard" : session.isListening ? "End" : "Close").lineLimit(1).fixedSize()
            }
            .buttonStyle(SmallButtonStyle(primary: false, compact: true))
            // The question points at End itself, not the middle of the screen (0.8.1).
            .confirmationDialog("End this meeting?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End meeting", role: .destructive) {
                    Task {
                        let id = session.meeting.id
                        await session.end()
                        // Gone (nothing heard) or put aside (too short to be a meeting): back to Home.
                        if store.meeting(id)?.isDeleted ?? true { dismiss() } else { endedID = id }
                    }
                }
                Button("Keep listening", role: .cancel) {}
            } message: {
                Text("The AI then writes a summary and action items that later meetings use as background.")
            }
            .accessibilityLabel(discard ? "Discard recording" : session.isListening ? "End meeting" : "Close")
            .accessibilityHint(discard ? "Throws this recording away. Nothing is kept or sent."
                               : session.isListening ? "Asks before ending. The AI then writes the summary." : "")
            .task(id: session.isListening) {
                discardTick = Date()
                let left = MeetingSession.discardWindow - Date().timeIntervalSince(session.meeting.startedAt)
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64((left + 0.5) * 1_000_000_000)) }
                discardTick = Date()
            }
        }
    }

    // MARK: The wave

    /// The voices, moving with what's heard: a sign it's listening, and a tap shows the words. When the brief says what the user missed, that takes its place on
    /// iPhone, so the brief still fits the screen.
    @ViewBuilder private var waveOrAway: some View {
        if let away = shown?.data?.away, let e = shown { AwayLine(text: away, from: e.from) }
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let hearing = transcriber.hearing(at: ctx.date)
            let fine = transcriber.isRunning && hearing == .clear && transcriber.problem == nil
            let loud: (() -> Double)? = transcriber.levelNow == nil ? nil : { Double(transcriber.levelNow ?? 0) * 8 }
            Button { showHeard = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if wide || shown?.data?.away == nil { PicWave(loudness: loud, paused: !transcriber.isRunning && !Demo.isOn)
                        .frame(height: shown == nil ? 130 : wide ? 60 : 54) }
                    if !fine { Label(statusText(hearing), systemImage: started ? "exclamationmark.triangle" : "ellipsis").font(Theme.Pic.subStrong).foregroundStyle(started ? Theme.warning : Theme.inkSecondary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(statusText(hearing))
            .accessibilityHint(Text("Shows everything heard since the last brief."))
        }
    }

    // MARK: Still open (iPad and Mac)

    @ViewBuilder private var openRows: some View {
        let open = session.stillOpen.filter { !session.isAnswered($0) }
        if open.isEmpty {
            Text(session.coversAll ? "This one covers all your projects." : session.focusProject == nil ? "Choose what this is about in the menu." : "Nothing from earlier meetings.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        ForEach(open.prefix(4)) { i in
            PicRow(title: i.text, detail: openWho(i)) {
                Button { session.setAnswered(i, true) } label: { PicBox().padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).padding(-10).accessibilityLabel("Answered: \(i.text)")
            } end: { EmptyView() }
        }
        if open.count > 4 { Button("\(open.count - 4) more") { showTools = true }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
    }

    private func openWho(_ i: MeetingFocus.OpenItem) -> String {
        if i.kind == .action { return "Waiting on \(i.who.map(MeetingBrief.first) ?? "someone")" }
        return session.canAnswer(i).map { "\(MeetingBrief.first($0)) can answer" } ?? i.since.map { "Since \(ShelfView.day($0))" } ?? ""
    }

    // MARK: Brief

    private var briefArea: some View {
        Group {
            if let entry = shown {
                // Nothing hides behind a More: it's laid out to fit, and with larger text or a longer brief it scrolls, with a fade to say so.
                ScrollView { briefContent(entry).fixedSize(horizontal: false, vertical: true) }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: Bool.self) { g in g.contentSize.height - g.contentOffset.y - g.containerSize.height > 8 } action: { _, more in moreBelow = more }
                    .overlay(alignment: .bottom) {
                        if moreBelow { LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom).frame(height: 28).allowsHitTesting(false) }
                    }
            } else {
                Text(workingEntry != nil ? "Writing your first brief\u{2026}" : "Tap Brief me when you want to understand what's being said.")
                    .font(Theme.Pic.question).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .opacity(workingEntry != nil && back == 0 ? 0.5 : 1)
        .offset(x: drag)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) * 1.5 { drag = v.translation.width / 3 } }
                .onEnded { v in
                    if abs(v.translation.width) > abs(v.translation.height) * 1.5 { if v.translation.width > 60 { showEarlier() } else if v.translation.width < -60 { showNewer() } }
                    withAnimation(reduceMotion ? nil : .snappy) { drag = 0 }
                }
        )
        .accessibilityAction(named: "Earlier brief") { showEarlier() }
        .accessibilityAction(named: "Newer brief") { showNewer() }
    }

    @ViewBuilder
    private func briefContent(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let q = entry.question {
                VStack(alignment: .leading, spacing: 2) {
                    Text("YOU ASKED").sectionLabel()
                    Text(q).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let t = entry.pastTitles, !t.isEmpty {
                        Text("With \(t.count == 1 ? "1 past meeting" : "\(t.count) past meetings"): \(t.joined(separator: ", "))")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .accessibilityElement(children: .combine)
            }
            if let data = entry.data {
                BriefView(data: data, wide: wide, onTerm: { openTerm = $0 }, leadLabel: entry.question == nil ? "What this is" : "Answer",
                          thumbs: QuickThumbs(up: store.learned.thumb(entry.question == nil ? "brief" : "answer", entry.id.uuidString)?.up) { session.rate(entry.id, $0) })
                if let b = data.backTo { Text("Back to \(b)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if let photos = data.photos, !photos.isEmpty { PhotoLines(notes: photos) }
            }
            if let c = entry.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: keepChange) }
            if let error = entry.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.warning)
                Button("Try again", action: entry.retry)
                    .font(Theme.callout.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Undo can hold this long after the meeting; it doesn't keep the session alive (0.9.6).
    private var keepChange: (ChatChange) -> Void {
        { [weak session = self.session, weak store = self.store] c in
            if let session { session.keepChange(c) } else { store?.keepChange(c) }
        }
    }

    private func showEarlier() {
        let count = finished.count
        guard back < count - 1 else { return }
        back += 1
        scheduleSnapBack()
    }

    private func showNewer() {
        guard back > 0 else { return }
        back -= 1
        scheduleSnapBack()
    }

    private func showLatest() {
        snapBack?.cancel()
        back = 0
        newWaiting = false
    }

    /// The meeting's timeline: briefs, questions asked and notes, by time (0.9.2).
    private var timelineRows: [TimelineRow] {
        let briefs = finished.map { e in
            TimelineRow(id: e.id, kind: e.question != nil ? .asked : .brief, at: e.date,
                        headline: e.question.map { "You asked: \($0)" } ?? (e.data?.headline ?? e.error ?? ""),
                        topics: e.data?.topics ?? [])
        }
        let notes = session.meeting.laps.flatMap { lap in
            (lap.notes ?? []).enumerated().map { i, n in TimelineRow(id: TimelineRow.noteID(lap.id, i), kind: .note, at: lap.endedAt, headline: n) }
        }
        return (briefs + notes).sorted { $0.at < $1.at }
    }

    private func select(_ id: UUID) {
        guard let i = finished.firstIndex(where: { $0.id == id }) else { return }
        snapBack?.cancel()
        back = finished.count - 1 - i
        if back == 0 { newWaiting = false }
    }

    /// Earlier briefs are a quick look: after 10 seconds the newest comes back.
    private func scheduleSnapBack() {
        // Earlier briefs no longer snap back after 10 seconds: going back in time is the point (0.9.2).
        snapBack?.cancel()
        if back == 0 { newWaiting = false }
    }

    // MARK: Hearing box

    private func statusText(_ h: LiveTranscriber.Hearing) -> String {
        if let problem = transcriber.problem { return problem }
        guard transcriber.isRunning else { return started ? "Stopped" : "Getting ready" }
        switch h {
        case .clear: return "Hearing"
        case .quiet: return "Too quiet. Move the \(Platform.deviceWord) closer."
        case .soundNoWords: return "Hearing sound, not words"
        }
    }

    nonisolated static func tail(_ text: String, words: Int) -> String {
        let parts = text.split(separator: " ")
        return parts.count <= words ? text : "…" + parts.suffix(words).joined(separator: " ")
    }

    private var heardSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    let text = session.currentLapText
                    ReadingText(text.isEmpty ? "Nothing heard since the last brief." : text, .body, color: text.isEmpty ? Theme.inkSecondary : Theme.ink)
                    if !transcriber.draft.isEmpty {
                        Text(transcriber.draft).font(Theme.body).foregroundStyle(Theme.inkSecondary)
                    }
                    if transcriber.isRunning {
                        Text(transcriber.engineLabel).font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .screenBackground()
            .navigationTitle("Heard since the last brief")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showHeard = false } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Undo

    @ViewBuilder
    private var undoBar: some View {
        if session.undoableLapID != nil {
            UndoNotice(text: "Brief started") { session.undoLap() }.transition(.opacity)
        }
    }

    // MARK: Speak-up cue (0.5)

    private func checkQuiet() {
        guard session.isListening, !currentText.isEmpty else { return }
        let minutes = Int(Date().timeIntervalSince(session.lastBriefAt) / 60)
        let auto = Features.paused ? 0 : SpeakUpCue.autoBriefMinutes
        if auto > 0, minutes >= auto, session.working.isEmpty, !session.closingLap {
            briefMe()
            return
        }
        let nudge = SpeakUpCue.nudgeMinutes
        if nudge > 0, minutes >= nudge, cue == nil, nudgedFor != session.lastBriefAt {
            nudgedFor = session.lastBriefAt
            cue = .quiet(minutes)
        }
    }

    private func clearQuietCue() {
        if case .quiet = cue { cue = nil }
    }

    private var currentText: String { session.currentLapText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func cueBanner(_ c: Cue) -> some View {
        let named: Bool = { if case .name = c { return true } else { return false } }()
        return HStack(spacing: 10) {
            if named {
                Image(systemName: "person.wave.2.fill")
                    .foregroundStyle(Theme.warning)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                switch c {
                case .name(let quote):
                    Text("Your name was just said").font(Theme.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("\u{201C}\(quote)\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                case .quiet(let m):
                    Text("\(m) minutes since your last brief").font(Theme.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Catch up on what's changed?").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            Spacer(minLength: 0)
            if named {
                Button { cue = nil; sayWhat() } label: {
                    Text("What do I say?").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.onAccent).lineLimit(1)
                        .padding(.horizontal, 12).frame(minHeight: 36)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.small)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain).fixedSize().accessibilityHint("One sentence you can say out loud, from what was just said")
            } else { Button { cue = nil; briefMe() } label: {
                Text("Brief me").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.small)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain) }
            Button { cue = nil } label: {
                Image(systemName: "xmark").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(named ? Theme.warning.opacity(0.14) : Theme.surfaceRaised).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.ground)))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(named ? Theme.warning.opacity(0.5) : Theme.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }

    // MARK: The key, when it's first needed (0.31)

    enum KeyFor: Identifiable {
        case now, from(MeetingSession.Stop), ask, note
        var id: String { switch self { case .now: return "now"; case .from: return "from"; case .ask: return "ask"; case .note: return "note" } }
    }

    private var keyMissing: Bool { Demo.isOn ? Demo.screen == "p-key" : Keychain.readAPIKey() == nil }

    private func briefMe(from stop: MeetingSession.Stop? = nil) {
        if keyMissing { needsKey = stop.map(KeyFor.from) ?? .now; return }
        Task { if let stop { await session.brief(from: stop) } else { await session.lap() } }
    }

    /// Their name came up: one sentence to say, not only what it's about (0.33). Brief me stays where it always is.
    private func sayWhat() {
        if keyMissing { needsKey = .ask; return }
        session.ask("My name was just said. What is one sentence I can say out loud right now?", includePast: false)
    }

    private func askNow() { if keyMissing { needsKey = .ask } else { showAsk = true } }

    /// The key is in: what was tapped goes ahead.
    private func keyAdded(_ k: KeyFor) {
        Task {
            // Once the sheet has gone.
            try? await Task.sleep(nanoseconds: 500_000_000)
            switch k {
            case .now: await session.lap()
            case .from(let stop): await session.brief(from: stop)
            case .ask: showAsk = true
            case .note: noteThis()
            }
        }
    }

    // MARK: Brief me: tap for now, hold and slide up to reach back (0.6)

    private var briefMeControl: some View {
        let stops = session.stops
        let chosen = slideIndex.map { stops[min($0, stops.count - 1)] }
        return VStack(spacing: 1) {
            Text(chosen.map { "Brief from \(stopShort($0))" } ?? "Brief me")
                .font(Theme.Pic.buttonWide)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let tip = chosen.map(stopDetail) ?? (slideTipSeen || Demo.isOn ? nil : "hold and slide up to go back") { Text(tip).font(Theme.caption2).lineLimit(1).minimumScaleFactor(0.7).opacity(0.85) }
        }
        .foregroundStyle(Theme.onButton)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.button))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let up = -g.translation.height
                    guard up > 24 || slideIndex != nil else { return }
                    let n = max(0, min(stops.count - 1, Int((up - 24) / 40)))
                    if slideIndex != n { slideIndex = n }
                }
                .onEnded { g in
                    if let k = slideIndex {
                        slideIndex = nil
                        slideTipSeen = true
                        let stop = stops[min(k, stops.count - 1)]
                        briefMe(from: stop)
                    } else if abs(g.translation.height) < 24 && abs(g.translation.width) < 40 {
                        briefMe()
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: slideIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brief me")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Briefs what's being said now. Use the actions to reach further back.")
        .accessibilityAction { briefMe() }
        .accessibilityActions {
            ForEach(stops) { stop in
                Button("Brief \(stopTitle(stop).lowercased())") { briefMe(from: stop) }
            }
        }
    }

    /// The list of turns that rises above Brief me while sliding.
    @ViewBuilder
    private var slideList: some View {
        if let k = slideIndex {
            let stops = session.stops
            VStack(alignment: .leading, spacing: 2) {
                Text("SLIDE UP TO GO FURTHER BACK · LET GO TO BRIEF")
                    .sectionLabel()
                    .padding(.horizontal, 6).padding(.bottom, 4)
                ForEach(Array(stops.enumerated().reversed()), id: \.element.id) { i, stop in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(stopShort(stop)).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                            .frame(width: 70, alignment: .leading)
                        Text(stopTitle(stop)).font(Theme.subheadline).foregroundStyle(Theme.ink).lineLimit(2)
                        if case .mark(let b) = stop, let t = b.topic {
                            Text(t).font(Theme.caption2.weight(.semibold)).foregroundStyle(Theme.accentText)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(Theme.line.opacity(0.16)))
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .fill(i == k ? Theme.line.opacity(0.14) : (i < k ? Theme.line.opacity(0.05) : Color.clear)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .strokeBorder(i == k ? Theme.rail.opacity(0.9) : Color.clear, lineWidth: 1))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .padding(.horizontal, 16)
            .padding(.bottom, 84)
            .transition(.opacity)
            .accessibilityHidden(true)
        }
    }

    private func stopTitle(_ s: MeetingSession.Stop) -> String { DeviceLink.stopTitle(s) }

    private func stopShort(_ s: MeetingSession.Stop) -> String {
        switch s {
        case .whole: return "the start"
        default: return Self.clock(s.at)
        }
    }

    private func stopDetail(_ s: MeetingSession.Stop) -> String {
        let m = max(1, Int(Date().timeIntervalSince(s.at) / 60))
        if case .mark(let b) = s, let t = b.topic { return "\(t) onward · \(m) min" }
        return "\(m) min"
    }

    // MARK: Control bar

    /// Brief me (now; hold and slide up to reach back) and Ask.
    private var controlBar: some View {
        HStack(spacing: 10) {
            briefMeControl
            NoteThisButton(tap: noteThis)
            Button { askNow() } label: {
                Text("Ask").font(Theme.Pic.buttonWide).lineLimit(1).foregroundStyle(Theme.ink).padding(.horizontal, wide ? 24 : 17).frame(minHeight: 58)
                    .floating(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()   // so Brief me can't squeeze it (0.5.1)
            .accessibilityLabel("Ask about this meeting")
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!started || session.closingLap)
        .opacity(started ? 1 : 0.5)
        .sensoryFeedback(.impact, trigger: session.meeting.laps.count)
    }

    // MARK: Note

    private var noteSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your note goes with the next brief. If it's a question, the AI answers it.")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.inkSecondary)
                TextField("Ask who owns the rollback plan", text: $noteText, axis: .vertical)
                    .focused($noting)
                    .onAppear { noting = true }
                    .lineLimit(2...6)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            }
            .padding()
            // Anywhere on the page types (0.63).
            .contentShape(Rectangle())
            .onTapGesture { noting = true }
            .screenBackground()
            .navigationTitle("Note")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showNote = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        session.addNote(noteText)
                        showNote = false
                    }
                    .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: Helpers

    private var noticeShown: Binding<Bool> {
        Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } })
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: d)
    }
}

/// The summary didn't come: what happened, that nothing is lost, and Try again (0.12).
struct SummaryFailed: View {
    let meetingID: UUID
    let why: String
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("The summary wasn't written", systemImage: "exclamationmark.triangle").font(Theme.heading()).foregroundStyle(Theme.ink)
            Text(why).font(Theme.callout).foregroundStyle(Theme.ink)
            Text("The meeting is saved. Jonas tries again when you next open the app.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            Button("Try again") {
                SummaryState.shared.failed[meetingID] = nil
                SummaryQueue.add(meetingID)
                SummaryQueue.resume(store: store)
            }
            .buttonStyle(SmallButtonStyle(primary: true))
        }
        .glassCard()
    }
}

/// "While you were away": what was said between the last brief and now, for a brief that covers only now (0.6).
struct AwayLine: View {
    let text: String
    let from: Date
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("WHILE YOU WERE AWAY · SINCE \(LiveMeetingView.clock(from))")
                        .sectionLabel()
                    Spacer(minLength: 4)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Text(text).font(Theme.subheadline).foregroundStyle(Theme.ink)
                    .lineLimit(open ? nil : 2).multilineTextAlignment(.leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("While you were away: \(text)")
    }
}
