import SwiftUI

/// The live meeting, built to be glanced at: the brief on top (it never needs scrolling), the hearing box under it,
/// and one bar of buttons at the bottom. Everything else is in the ••• menu.
struct LiveMeetingView: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("briefMode") private var modeRaw = BriefMode.understand.rawValue
    @State private var started = false
    @State private var confirmEnd = false
    /// The time End's Discard label was last worked out (0.8.1).
    @State private var discardTick = Date()
    @State private var showNote = false
    @State private var noteText = ""
    @State private var showRename = false
    @State private var openTerm: BriefData.Term?
    @State private var showLink = false
    @State private var showQuestions = false
    @State private var showAsk = false
    @State private var showCueSettings = false
    @State private var moreBelow = false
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(NewLayout.key) private var newLayout = NewLayout.byDefault
    @State private var nameText = ""
    @State private var showThread = false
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

    private var mode: BriefMode { BriefMode(rawValue: modeRaw) ?? .understand }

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
                  data: lap.briefData ?? lap.brief.map(BriefJSON.fallback), error: lap.briefError,
                  retry: { session.brief(lapID: lap.id) })
        }
        let rebriefEntries = session.meeting.rebriefs.map { r in
            let first = laps.first { $0.number == r.fromLap }
            let last = laps.first { $0.number == r.toLap }
            return Entry(id: r.id, date: r.createdAt, label: r.label,
                         from: first?.startedAt ?? session.meeting.startedAt, to: last?.endedAt ?? r.createdAt,
                         data: r.briefData ?? r.text.map(BriefJSON.fallback), error: r.error,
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
        entries.filter { !session.working.contains($0.id) && ($0.data != nil || $0.error != nil) }
    }

    private var shown: Entry? {
        let f = finished
        guard !f.isEmpty else { return nil }
        return f[max(0, f.count - 1 - min(back, f.count - 1))]
    }

    var body: some View {
        if let id = endedID {
            if newLayout { SettleView(meetingID: id) { dismiss() }.environmentObject(store) }
            else { EndSummaryView(meetingID: id) { dismiss() }.environmentObject(store) }
        } else {
            liveBody
        }
    }

    private var liveBody: some View {
        HStack(alignment: .top, spacing: 16) {
            if roomy {
                BriefTimeline(rows: timelineRows, selected: shown?.id, newWaiting: newWaiting, select: select, latest: showLatest)
                    .frame(width: 260)
                    .padding(.top, 8)
            }
            VStack(spacing: 12) {
                topRow
                FocusBar(session: session, showsStillOpen: !wide)
                spanBar
                if let cue { cueBanner(cue) }
                if !roomy, finished.count > 1 {
                    BriefDots(count: finished.count, index: finished.count - 1 - back, newWaiting: newWaiting,
                              label: { i in finished.indices.contains(i) ? (finished[i].question ?? finished[i].data?.headline ?? "") : "" },
                              pick: { i in back = finished.count - 1 - i; scheduleSnapBack() },
                              latest: showLatest, list: { showThread = true })
                }
                briefArea
                    .layoutPriority(1)   // the brief takes every bit of spare height
                HStack(alignment: .top, spacing: 8) {
                    hearingBox
                    AddButton(addPhoto: { session.addPhoto($0) }, addFile: { session.addFile(name: $0, type: $1, data: $2) },
                              waiting: session.pendingPhotos.count + (session.meeting.files ?? []).filter { $0.seen != true }.count)
                }
                .fixedSize(horizontal: false, vertical: true)
                // Voices told apart by the device take the place of tapping who's talking, once there are any (0.14).
                if (session.meeting.voices ?? []).isEmpty {
                    SpeakerRow(names: session.speakerChoices, selected: session.pendingSpeakers) { session.tagSpeaker($0) }
                } else if !wide {
                    TalkingPanel(session: session, transcriber: transcriber)
                }
                undoBar
                controlBar
            }
            .frame(maxWidth: 640)
            if wide {
                VStack(spacing: 12) {
                    if !(session.meeting.voices ?? []).isEmpty { TalkingPanel(session: session, transcriber: transcriber, wide: true) }
                    // Still open on the project stays in view beside the meeting (0.9.2).
                    if session.focusProject != nil {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("STILL OPEN · \((session.focusProject ?? "").uppercased())").sectionLabel()
                                StillOpenList(session: session)
                            }
                            .padding(14)
                        }
                        .frame(maxHeight: 300)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                    }
                    NotesPanel(notes: allNotes, add: { session.addNote($0) }, makeAction: { session.makeAction(fromNote: $0) })
                }
                .frame(width: 320)
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: wide ? 1300 : 640)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .overlay {
            if slideIndex != nil { Theme.scrim.ignoresSafeArea().allowsHitTesting(false) }
        }
        .overlay(alignment: .bottom) { slideList.allowsHitTesting(false) }
        .animation(.easeOut(duration: 0.15), value: slideIndex == nil)
        .screenBackground()
        .fileDrop { session.addFile(name: $0, type: $1, data: $2) }
        .sensoryFeedback(.success, trigger: finished.count)

        .sheet(isPresented: $showNote) { noteSheet.sheetStyle() }
        .sheet(item: $openTerm) { t in TermSheet(term: t).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showLink) { ShowOnDeviceSheet().sheetStyle() }
        .sheet(isPresented: $showQuestions) { QuestionsView(session: session).sheetStyle() }
        .sheet(isPresented: $showCueSettings) { CueSettingsSheet().sheetStyle() }
        .onChange(of: session.nameCue) { _, c in
            guard let c else { return }
            lastNameCue = c.at
            cue = .name(c.quote)
            Platform.announce("Your name was just said.")
        }
        .task(id: started) {
            // Every 30 seconds: the quiet nudge and, if turned on, automatic briefs (0.5).
            while started, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                checkQuiet()
            }
        }
        // The quiet nudge goes away as soon as the user briefs, asks or looks at a brief.
        .onChange(of: session.working.count) { _, n in if n > 0 { clearQuietCue() } }
        .onChange(of: session.lastBriefAt) { _, _ in clearQuietCue() }
        .onChange(of: back) { _, _ in clearQuietCue() }
        .sheet(isPresented: $showAsk) { AskSheet(session: session) { showLatest() }.sheetStyle() }
        .sheet(item: $openTopic) { t in TopicThreadView(meeting: session.meeting, topic: t.name).sheetStyle() }
        .alert("Meeting name", isPresented: $showRename) {
            TextField("Meeting name", text: $nameText)
            Button("Save") { session.rename(nameText) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showThread) {
            ThreadView(session: session, transcriber: transcriber).environmentObject(store).sheetStyle()
        }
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
                case "ask": showAsk = true
                case "topic": openTopic = TopicRef(name: "Database cutover")
                case "summary": endedID = Demo.pastID
                default: break
                }
            }
        }
        .onChange(of: finished.count) { old, new in
            // Reading an earlier brief: stay on it and offer the new one (0.9.2).
            if back > 0, new > old { back += new - old; newWaiting = true } else { back = 0; newWaiting = false }
            cue = nil
            if new > old { Platform.announce("New brief.") }
        }
    }

    // MARK: Top row

    private var styleInMenu: Bool { typeSize.isAccessibilitySize || newLayout }
    private var stylePicker: some View {
        Picker("Brief style", selection: $modeRaw) {
            Text("Understand").tag(BriefMode.understand.rawValue)
            Text("Catch up").tag(BriefMode.catchUp.rawValue)
        }
    }

    private var topRow: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(shown?.label ?? "Listening")
                    .font(Theme.heading())
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                // What the brief covers, in the top row so the brief gets the line (0.4).
                if workingEntry != nil {
                    Text("Writing a new brief").font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                } else if let entry = shown {
                    Text("\(Self.clock(entry.from)) to \(Self.clock(entry.to))")
                        .font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
            if back > 0 {
                Button("Latest") { showLatest() }
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 4)
            // With large text, or in the new layout, it's in the menu: End must never be pushed off the screen (0.12).
            if !styleInMenu { stylePicker.pickerStyle(.segmented).fixedSize() }
            Menu {
                if styleInMenu { stylePicker }
                if !wide {
                    Button { noteText = ""; showNote = true } label: { Label("Add a note", systemImage: "pencil") }
                }
                Button { DeviceLink.shared.host(session); showLink = true } label: {
                    Label("Show on another device", systemImage: "ipad.and.iphone")
                }
                Button { nameText = session.meeting.title; showRename = true } label: {
                    Label("Rename meeting", systemImage: "character.cursor.ibeam")
                }
                Menu {
                    ForEach(session.stops) { stop in
                        Button(stopTitle(stop)) { Task { await session.brief(from: stop) } }
                    }
                } label: { Label("Brief a longer stretch", systemImage: "clock.arrow.circlepath") }
                Button { showQuestions = true } label: { Label("My questions", systemImage: "questionmark.bubble") }
                Button { showCueSettings = true } label: { Label("When to tap you", systemImage: "bell.badge") }
                Button { showThread = true } label: { Label("Read the full thread", systemImage: "text.bubble") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(Theme.heading())
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More")
            // End sits in plain sight (0.7): quiet warning text, and it still asks first.
            // For the first 30 seconds it reads Discard instead: one tap, nothing kept (0.8.1, mistaken starts).
            // No once-a-second timer around End (Fable review #8): the label is redrawn when the session changes,
            // and once more when the 30 seconds are up (discardTick). The tap checks again at the moment of the tap.
            let discard = session.inDiscardWindow(now: discardTick)
            Button {
                if session.inDiscardWindow() {
                    Task {
                        DeviceLink.shared.stop()
                        await session.discard()
                        dismiss()
                    }
                } else if session.isListening { confirmEnd = true } else { dismiss() }
            } label: {
                Text(discard ? "Discard" : session.isListening ? "End" : "Close")
                    .font(Theme.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(Theme.warning)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .overlay(Capsule().strokeBorder(Theme.warning.opacity(0.5), lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The question points at End itself, not the middle of the screen (0.8.1).
            .confirmationDialog("End this meeting?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End meeting", role: .destructive) {
                    Task {
                        let id = session.meeting.id
                        DeviceLink.shared.stop()
                        await session.end()
                        // Gone (nothing heard) or put aside (too short to be a meeting): back to Home.
                        if store.meeting(id)?.isDeleted ?? true { dismiss() } else { endedID = id }
                    }
                }
                Button("Keep listening", role: .cancel) {}
            } message: {
                Text("Claude then writes a summary and action items that later meetings use as background.")
            }
            .accessibilityLabel(discard ? "Discard recording" : session.isListening ? "End meeting" : "Close")
            .accessibilityHint(discard ? "Throws this recording away. Nothing is kept or sent."
                               : session.isListening ? "Asks before ending. Claude then writes the summary." : "")
            .task(id: session.isListening) {
                discardTick = Date()
                let left = MeetingSession.discardWindow - Date().timeIntervalSince(session.meeting.startedAt)
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64((left + 0.5) * 1_000_000_000)) }
                discardTick = Date()
            }
        }
    }

    // MARK: Span bar

    /// Shows which minutes of the meeting the brief covers, and a moving line while a brief is being written.
    private var spanBar: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let start = session.meeting.startedAt
            let total = max(60, context.date.timeIntervalSince(start))
            let entry = shown
            let a = entry.map { max(0, $0.from.timeIntervalSince(start)) / total } ?? 0
            let b = entry.map { min(1, max(0, $0.to.timeIntervalSince(start)) / total) } ?? 0
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.hairline)
                        if entry != nil {
                            Capsule().fill(Theme.line)
                                .frame(width: max(6, geo.size.width * (b - a)))
                                .offset(x: geo.size.width * a)
                        }
                        if workingEntry != nil { WorkingLine(reduceMotion: reduceMotion) }
                    }
                }
                .frame(height: 4)
            }
            .accessibilityLabel(entry.map { "Covers \(Self.clock($0.from)) to \(Self.clock($0.to))" } ?? "No brief yet")
        }
    }

    // MARK: Brief

    private var briefArea: some View {
        Group {
            if let entry = shown {
                // Scrolls when the brief is longer than the card, with a fade and "More" so nothing is cut
                // off without a sign (0.6.1).
                ScrollView {
                    briefContent(entry).fixedSize(horizontal: false, vertical: true)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentSize.height - g.contentOffset.y - g.containerSize.height > 8
                } action: { _, more in moreBelow = more }
                .overlay(alignment: .bottom) {
                    if moreBelow {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [Theme.surface.opacity(0), Theme.surface], startPoint: .top, endPoint: .bottom)
                                .frame(height: 36)
                            Label("More", systemImage: "chevron.down")
                                .font(Theme.caption.weight(.semibold))
                                .foregroundStyle(Theme.accentText)
                                .frame(maxWidth: .infinity)
                                .background(Theme.surface)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(workingEntry != nil ? "Writing your first brief…" : "Tap Brief me when you want to understand what's being said.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.inkSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
        .opacity(workingEntry != nil && back == 0 ? 0.5 : 1)
        .offset(x: drag)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) { drag = v.translation.width / 3 } }
                .onEnded { v in
                    if v.translation.width > 60 { showEarlier() } else if v.translation.width < -60 { showNewer() }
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
            if let away = entry.data?.away {
                AwayLine(text: away, from: entry.from)
            }
            if let data = entry.data {
                if let topics = data.topics, !topics.isEmpty {
                    TopicChips(topics: topics, backTo: data.backTo) { openTopic = TopicRef(name: $0) }
                }
                BriefView(data: data, mode: entry.question == nil ? mode : .understand, onTerm: { openTerm = $0 },
                          leadLabel: entry.question == nil ? "What this is" : "Answer",
                          onSave: { session.toggleSaved($0) }, saved: session.meeting.savedForLater ?? [])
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

    private var hearingBox: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let hearing = transcriber.hearing(at: context.date)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(dotColor(hearing))
                        .frame(width: 8, height: 8)
                    Text(statusText(hearing))
                        .font(Theme.caption.weight(.semibold))
                        .foregroundStyle(hearing == .clear ? Theme.inkSecondary : Theme.warning)
                    Spacer()
                }
                latestWords
                    .lineLimit(1)   // a sign the app is listening; the full text is one tap away (0.4)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            .contentShape(Rectangle())
            .onTapGesture { showHeard = true }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows everything heard since the last brief.")
        }
    }

    private func dotColor(_ h: LiveTranscriber.Hearing) -> Color {
        guard transcriber.isRunning else { return Theme.inkFaint }
        return h == .clear ? Theme.live : Theme.warning
    }

    private func statusText(_ h: LiveTranscriber.Hearing) -> String {
        if let problem = transcriber.problem { return problem }
        guard transcriber.isRunning else { return started ? "Stopped" : "Getting ready" }
        switch h {
        case .clear: return "Hearing"
        case .quiet: return "Too quiet. Move the phone closer."
        case .soundNoWords: return "Hearing sound, not words"
        }
    }

    /// The last words heard: settled words in full ink, words still being worked out lighter.
    private var latestWords: Text {
        let settled = Self.tail(transcriber.settledPieces.joined(separator: " "), words: 40)
        let draft = transcriber.draft
        if settled.isEmpty && draft.isEmpty {
            return Text(transcriber.isRunning ? "Listening…" : " ").font(Theme.callout).foregroundColor(Theme.inkSecondary)
        }
        return Text(settled).font(Theme.callout).foregroundColor(Theme.ink)
            + Text(draft.isEmpty ? "" : (settled.isEmpty ? "" : " ") + draft).font(Theme.callout).foregroundColor(Theme.inkSecondary)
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
                    Text(text.isEmpty ? "Nothing heard since the last brief." : text)
                        .font(Theme.body)
                        .foregroundStyle(text.isEmpty ? Theme.inkSecondary : Theme.ink)
                        .textSelection(.enabled)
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
            HStack {
                Text("Brief started").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer()
                Button("Undo") { session.undoLap() }
                    .font(Theme.callout.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            .transition(.opacity)
            .accessibilityElement(children: .contain)
        }
    }

    // MARK: Speak-up cue (0.5)

    private func checkQuiet() {
        guard session.isListening, !currentText.isEmpty else { return }
        let minutes = Int(Date().timeIntervalSince(session.lastBriefAt) / 60)
        let auto = SpeakUpCue.autoBriefMinutes
        if auto > 0, minutes >= auto, session.working.isEmpty, !session.closingLap {
            Task { await session.lap() }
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
            Button { cue = nil; Task { await session.lap() } } label: {
                Text("Brief me").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.small)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            Button { cue = nil } label: {
                Image(systemName: "xmark").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(named ? Theme.warning.opacity(0.14) : Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(named ? Theme.warning.opacity(0.5) : Theme.hairline, lineWidth: 0.5))
        .sensoryFeedback(.warning, trigger: lastNameCue)
        .accessibilityElement(children: .contain)
    }

    // MARK: Brief me: tap for now, hold and slide up to reach back (0.6)

    private var briefMeControl: some View {
        let stops = session.stops
        let chosen = slideIndex.map { stops[min($0, stops.count - 1)] }
        return VStack(spacing: 1) {
            Text(chosen.map { "Brief from \(stopShort($0))" } ?? "Brief me")
                .font(Theme.lapButton)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(chosen.map(stopDetail) ?? (slideTipSeen ? "" : "hold and slide up to go back"))
                .font(Theme.caption2)
                .lineLimit(1)
                .opacity(chosen == nil && slideTipSeen ? 0 : 0.85)
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Theme.accent)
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
                        Task { await session.brief(from: stop) }
                    } else if abs(g.translation.height) < 24 && abs(g.translation.width) < 40 {
                        Task { await session.lap() }
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: slideIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brief me")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Briefs what's being said now. Use the actions to reach further back.")
        .accessibilityAction { Task { await session.lap() } }
        .accessibilityActions {
            ForEach(stops) { stop in
                Button("Brief \(stopTitle(stop).lowercased())") { Task { await session.brief(from: stop) } }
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

    private func stopTitle(_ s: MeetingSession.Stop) -> String {
        switch s {
        case .mark(let b): return "\u{201C}\(b.words)\u{201D}"
        case .lastBrief: return "Since your last brief"
        case .whole: return "The whole meeting"
        }
    }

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

    /// One joined bar: Brief me (now; hold and slide up to reach back) and Ask (0.6).
    private var controlBar: some View {
        HStack(spacing: 0) {
            briefMeControl
            Button { showAsk = true } label: {
                Label("Ask", systemImage: "bubble.left")
                    .font(Theme.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 84)   // fixed, so Brief me can't squeeze it (0.5.1)
            .accessibilityLabel("Ask about this meeting")
        }
        .fixedSize(horizontal: false, vertical: true)   // never taller than its buttons
        .background(Theme.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .platinumRail(cornerRadius: Theme.Radius.card)
        .disabled(!started || session.closingLap)
        .opacity(started ? 1 : 0.5)
        .sensoryFeedback(.impact, trigger: session.meeting.laps.count)
    }

    // MARK: Note

    private var noteSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your note goes with the next brief. If it's a question, Claude answers it.")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.inkSecondary)
                TextField("Ask who owns the rollback plan", text: $noteText, axis: .vertical)
                    .lineLimit(2...6)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                Spacer()
            }
            .padding()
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

/// A short line sliding along the span bar while Claude writes. Still when Reduce Motion is on.
private struct WorkingLine: View {
    let reduceMotion: Bool
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Theme.live)
                .frame(width: geo.size.width * 0.25)
                .offset(x: reduceMotion ? 0 : (geo.size.width * 0.75) * phase)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { phase = 1 }
                }
        }
        .accessibilityHidden(true)
    }
}

/// After a meeting ends: what happened and what's yours to do, with one decision, keep the actions.
struct EndSummaryView: View {
    @EnvironmentObject private var store: MeetingStore
    let meetingID: UUID
    let done: () -> Void
    @State private var dropped: Set<UUID> = []
    @ObservedObject private var summaries = SummaryState.shared

    private var meeting: Meeting? { store.meeting(meetingID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let m = meeting {
                VStack(alignment: .leading, spacing: 6) {
                    Text(header(m)).sectionLabel()
                    Text(m.title).font(Theme.title()).foregroundStyle(Theme.ink)
                }
                if let summary = m.summary {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(summary).font(Theme.body).foregroundStyle(Theme.ink)
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                            let actions = m.actions ?? []
                            if !actions.isEmpty {
                                Text("Actions from this meeting").sectionLabel()
                                ForEach(actions) { a in
                                    Button {
                                        if dropped.contains(a.id) { dropped.remove(a.id) } else { dropped.insert(a.id) }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: dropped.contains(a.id) ? "square" : "checkmark.square.fill")
                                                .foregroundStyle(dropped.contains(a.id) ? Theme.inkSecondary : Theme.accentText)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(a.text).font(Theme.callout)
                                                    .foregroundStyle(dropped.contains(a.id) ? Theme.inkSecondary : Theme.ink)
                                                    .strikethrough(dropped.contains(a.id))
                                                    .multilineTextAlignment(.leading)
                                                // Who owes it, so other people's actions aren't read as yours (0.5).
                                                let who = [a.mine == true ? "You" : a.owner, a.due.map { "due \($0)" }].compactMap { $0 }.joined(separator: " · ")
                                                if !who.isEmpty {
                                                    Text(who).font(Theme.caption)
                                                        .foregroundStyle(a.mine == true ? Theme.accentText : Theme.inkSecondary)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(12)
                                        .frame(minHeight: 44)
                                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityValue(dropped.contains(a.id) ? "Not kept" : "Kept")
                                    .accessibilityHint("Tap to keep or drop this action.")
                                }
                                Text("Tap an action to drop it from your list.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                        }
                    }
                } else if let why = summaries.failed[meetingID] {
                    SummaryFailed(meetingID: meetingID, why: why)
                    Spacer()
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(Keychain.readAPIKey() == nil ? "Add your Claude key in Settings to get a summary." : "Writing the summary and your actions…")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer()
                }
            }
            Spacer(minLength: 0)
            Button(action: keep) {
                Text(buttonTitle)
                    .font(Theme.lapButton)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.card)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }

    private var keptCount: Int { (meeting?.actions ?? []).filter { !dropped.contains($0.id) }.count }

    private var buttonTitle: String {
        guard meeting?.summary != nil, keptCount > 0 else { return "Done" }
        // Everyone's actions are kept with the meeting; only the reader's are "mine" (0.6.1).
        let mine = (meeting?.actions ?? []).filter { !dropped.contains($0.id) && $0.mine == true }.count
        if mine == keptCount { return keptCount == 1 ? "Keep my action" : "Keep my \(keptCount) actions" }
        return keptCount == 1 ? "Keep 1 action" : "Keep \(keptCount) actions"
    }

    private func keep() {
        store.keepActions(meetingID, dropping: dropped)
        done()
    }

    private func header(_ m: Meeting) -> String {
        let mins = Int(((m.endedAt ?? Date()).timeIntervalSince(m.startedAt) / 60).rounded())
        let briefs = m.laps.filter { $0.brief != nil }.count + m.rebriefs.filter { $0.text != nil }.count
        return "\(mins) min · \(briefs == 1 ? "1 brief" : "\(briefs) briefs")"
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
