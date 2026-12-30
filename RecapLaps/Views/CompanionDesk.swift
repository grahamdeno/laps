import SwiftUI

/// The meeting on the user's other device (0.31): the same screen as the one that's recording, as approved. Everything done here goes over the direct link and
/// lands in that meeting: Brief me, Ask, notes, actions, thumbs, photos and files, who's talking, and ending it.
struct CompanionDesk: View {
    let state: LinkState
    @ObservedObject var link: DeviceLink
    let leave: () -> Void
    @State private var naming = false
    @State private var selected: UUID?
    @State private var lastSeen: UUID?
    @State private var asking = false
    @FocusState private var askTyping: Bool
    @State private var question = ""
    @State private var askProject = true
    @State private var showNotes = false
    @State private var showOpen = false
    @State private var showTools = false
    @State private var showHeard = false
    @State private var confirmEnd = false
    @State private var noteOpen = Demo.isOn && Demo.screen == "p-note-desk"
    @State private var namingItem = false
    @State private var itemText = ""
    @State private var showAgenda = false
    private var items: [MeetingItem] { state.items ?? [] }
    private var current: MeetingItem? { items.first { $0.talked?.last.map { $0.to == nil } ?? false } }
    /// Tapped here, and the recording device hasn't said it's writing yet.
    @State private var noteAsked = false
    @State private var ending = false
    @State private var moreBelow = false
    @State private var screenWidth: CGFloat = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private var wide: Bool { screenWidth >= 760 }
    #endif

    private var entries: [LinkEntry] { state.entries ?? [] }
    private var shown: LinkEntry? { entries.first { $0.id == selected } ?? entries.last }
    /// Room for the briefs so far beside the brief and the right column (Fable 0.9.2 #5).
    private var roomy: Bool { wide && screenWidth >= 1100 }
    /// A newer entry arrived since the reader went back to an earlier one.
    private var newWaiting: Bool { selected != nil && entries.last?.id != lastSeen }
    private var other: String { link.connectedNames.first ?? "other device" }
    private var linked: Bool { link.role == .joined }
    private var toSay: [String] { (shown?.data ?? state.brief)?.toSay ?? [] }

    private func pick(_ id: UUID?) {
        selected = id == entries.last?.id ? nil : id
        lastSeen = entries.last?.id
    }

    private var rows: [TimelineRow] {
        let briefs = entries.map { e in
            TimelineRow(id: e.id, kind: e.question != nil ? .asked : .brief, at: e.at,
                        headline: e.question.map { "You asked: \($0)" } ?? (e.data?.headline ?? e.error ?? ""), topics: e.data?.topics ?? [])
        }
        let notes = entries.flatMap { e in
            (e.notes ?? []).enumerated().map { i, n in TimelineRow(id: TimelineRow.noteID(e.id, i), kind: .note, at: e.at, headline: n) }
        }
        return (briefs + notes).sorted { $0.at < $1.at }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 34) {
            if roomy {
                VStack(alignment: .leading, spacing: 18) {
                    if !items.isEmpty { AgendaColumn(items: items, current: current?.id, pick: { link.onItem($0) }, open: { showAgenda = true }).frame(maxHeight: items.count > 6 ? 420 : nil).layoutPriority(1) }
                    SoFar(rows: rows, selected: shown?.id, newWaiting: newWaiting, select: { pick($0) }, latest: { pick(nil) })
                }
                .frame(width: 230)
            }
            middle.frame(maxWidth: 640)
            if wide { right.frame(width: noteOpen ? (roomy ? 340 : 310) : roomy ? 250 : 280) }
        }
        .padding(.horizontal, wide ? 44 : 18).padding(.top, wide ? 32 : 12).padding(.bottom, wide ? 24 : 8)
        .frame(maxWidth: wide ? 1300 : 640, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .screenBackground()
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: Binding(get: { noteOpen && !wide }, set: { if !$0 { noteOpen = false } })) { ItemNoteSheet { noteCard } }
        .sheet(isPresented: $showAgenda) { AgendaSheet(title: state.title, when: "", items: items, save: { link.setAgenda($0) }).sheetStyle() }
        .namingItem($namingItem, $itemText) { link.onItem(named: $0) }
        .onChange(of: state.noteWriting) { _, _ in noteAsked = false }
        .task(id: noteAsked) { if noteAsked { try? await Task.sleep(nanoseconds: 4_000_000_000); if !Task.isCancelled { noteAsked = false } } }
        .fileDrop { name, type, data in link.addFile(name: name, type: type, data: data) }
        .sheet(isPresented: $showNotes) { page("Notes", $showNotes) { notes.padding(16) } }
        .sheet(isPresented: $showOpen) { page("Still open", $showOpen) { ScrollView { VStack(alignment: .leading, spacing: 12) { openRows(all: true) }.padding(18) } } }
        .sheet(isPresented: $showTools) { page("In this meeting", $showTools) { tools } }
        .sheet(isPresented: $showHeard) {
            page("What it's hearing", $showHeard) {
                ScrollView { ReadingText(state.hearing.isEmpty ? "Nothing heard since the last brief." : state.hearing, .body).padding().frame(maxWidth: .infinity, alignment: .leading) }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $asking) { askSheet.sheetStyle() }
        .sheet(isPresented: $naming) { MeetingNameSheet(title: state.title, started: state.startedAt ?? Date(), use: { link.name($0.title, start: $0.start) }, rename: { link.name($0) }).sheetStyle() }
        .confirmationDialog("End this meeting?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End meeting", role: .destructive) { ending = true; link.endMeeting() }
            Button("Keep listening", role: .cancel) {}
        } message: {
            Text("Your \(other) stops recording. The AI then writes a summary, and what changed shows here.")
        }
        .sensoryFeedback(.success, trigger: entries.count)
    }

    private func page<C: View>(_ title: String, _ open: Binding<Bool>, @ViewBuilder _ content: () -> C) -> some View {
        NavigationStack {
            content().screenBackground().navigationTitle(title).inlineTitle()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { open.wrappedValue = false } } }
        }
        .sheetStyle()
    }

    // MARK: Middle

    private var middle: some View {
        VStack(alignment: .leading, spacing: wide ? 15 : 13) {
            topRow
            trouble
            wave
            if !roomy, !items.isEmpty { ItemStrip(items: items, current: current, pick: { link.onItem($0) }, name: { namingItem = true }, agenda: { showAgenda = true }) }
            briefArea.layoutPriority(1)
            bar
        }
    }

    private func under(_ now: Date) -> String {
        if ending { return "Ending" }
        if state.working { return "Writing a brief" }
        let from = "On your \(other)"
        guard let at = state.startedAt else { return from }
        let m = Int(now.timeIntervalSince(at) / 60)
        return "\(m < 1 ? "Just started" : m == 1 ? "1 minute" : "\(m) minutes"). \(from)"
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            LiveTitle(title: state.title, tap: { naming = true }) {
                TimelineView(.periodic(from: .now, by: 20)) { ctx in Text(under(ctx.date)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
            }
            if selected != nil { Button(newWaiting ? "New brief" : "Latest") { pick(nil) }.buttonStyle(SmallButtonStyle(primary: newWaiting, compact: true)).fixedSize() }
            menu
            Button(ending ? "Ending" : "End") { confirmEnd = true }
                .buttonStyle(SmallButtonStyle(primary: false, compact: true)).disabled(!state.listening || !linked || ending)
                .accessibilityLabel("End meeting").accessibilityHint("Asks before ending. Your \(other) stops recording.")
        }
    }

    /// What the menu's items depend on; not the words as they arrive.
    private var menuKey: [String] {
        var key: [String] = [wide.description, roomy.description, shown?.id.uuidString ?? "", state.suggested ?? "", state.project ?? ""]
        func add(_ list: [String]) { key.append("-"); key.append(contentsOf: list) }
        add(state.speakers ?? [])
        add(state.talking ?? [])
        add(toSay)
        add(state.saved ?? [])
        add(stops.map(\.title))
        add(entries.map { $0.id.uuidString })
        return key
    }

    private var menu: some View {
        CalmMenu(key: menuKey) {
            Section {
                if !wide { Button { showNotes = true } label: { Label("Notes", systemImage: "pencil") } }
                Button { showAgenda = true } label: { Label("Agenda", systemImage: "list.number") }
                Button { showTools = true } label: { Label("Add a photo or file", systemImage: "paperclip") }
                if !(state.speakers ?? []).isEmpty {
                    Menu {
                        ForEach(state.speakers ?? [], id: \.self) { n in
                            Button { link.speaker(n) } label: { if state.talking?.contains(n) == true { Label(n, systemImage: "checkmark") } else { Text(n) } }
                        }
                    } label: { Label("Who's talking", systemImage: "person.wave.2") }
                }
                Button { showTools = true } label: { Label(state.suggested.map { "Is this about \($0)?" } ?? state.project.map { "About \($0)" } ?? "What this is about", systemImage: "folder") }
                if !wide { Button { showOpen = true } label: { Label("Still open", systemImage: "circle.dashed") } }
                if !toSay.isEmpty {
                    Menu {
                        ForEach(toSay, id: \.self) { v in Button { link.save(v) } label: { if state.saved?.contains(v) == true { Label(v, systemImage: "checkmark") } else { Text(v) } } }
                    } label: { Label("Save something to say later", systemImage: "bookmark") }
                }
            }
            Section {
                if !stops.isEmpty { Menu { ForEach(stops) { s in Button(s.title) { brief(from: s) } } } label: { Label("Brief a longer stretch", systemImage: "clock.arrow.circlepath") } }
                if !roomy, entries.count > 1 {
                    Menu {
                        ForEach(entries.reversed()) { e in
                            let words = "\(e.at.clock): \(e.question ?? e.data?.headline ?? "Brief")"
                            Button { pick(e.id) } label: { if e.id == shown?.id { Label(words, systemImage: "checkmark") } else { Text(words) } }
                        }
                    } label: { Label("Earlier briefs, \(entries.count - 1)", systemImage: "rectangle.stack") }
                }
                Button { showHeard = true } label: { Label("What it's hearing", systemImage: "waveform") }
            }
            Section { Button { naming = true } label: { Label("Rename meeting", systemImage: "character.cursor.ibeam") }; Button(action: leave) { Label("Close here, keep recording", systemImage: "xmark") } }
        } face: {
            Image(systemName: "ellipsis").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 41)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                .overlay(alignment: .topTrailing) { if state.suggested != nil { Circle().fill(Theme.pink).frame(width: 12, height: 12).offset(x: 3, y: -3) } }
                .contentShape(Rectangle().inset(by: -3))
        }
        .equatable()
        .accessibilityLabel(state.suggested != nil ? "More. Something here has a question for you" : "More")
    }

    /// Anything that isn't as it should be: the link, or what the recording device hears.
    @ViewBuilder private var trouble: some View {
        let words: String? = !linked ? (link.problem ?? "Reconnecting to the recording device\u{2026}") + (link.waitingCount > 0 ? " \(link.waitingCount) waiting to send." : "")
            : link.problem ?? state.notice ?? (state.listening || ending ? state.trouble : "Recording stopped")
        if let words {
            Label(words, systemImage: linked ? "exclamationmark.triangle" : "arrow.triangle.2.circlepath").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.updatesFrequently)
        }
    }

    @ViewBuilder private var wave: some View {
        if let away = shown?.data?.away, let e = shown {
            AwayLine(text: away, from: entries.last { $0.at < e.at }?.at ?? state.startedAt ?? e.at)
        }
        if wide || shown?.data?.away == nil {
            Button { showHeard = true } label: {
                PicWave(paused: !state.listening || !linked).frame(height: shown == nil ? 130 : wide ? 60 : 54).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(state.listening ? "Hearing on your \(other)" : "Recording stopped").accessibilityHint("Shows what it's hearing.")
        }
    }

    private var briefArea: some View {
        Group {
            if let e = shown {
                ScrollView { brief(e).fixedSize(horizontal: false, vertical: true) }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: Bool.self) { g in g.contentSize.height - g.contentOffset.y - g.containerSize.height > 8 } action: { _, more in moreBelow = more }
                    .overlay(alignment: .bottom) {
                        if moreBelow { LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom).frame(height: 28).allowsHitTesting(false) }
                    }
            } else {
                Text(state.working ? "Writing your first brief\u{2026}" : "Tap Brief me when you want to understand what's being said.")
                    .font(Theme.Pic.question).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(state.working && selected == nil ? 0.5 : 1)
    }

    @ViewBuilder private func brief(_ e: LinkEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let q = e.question {
                VStack(alignment: .leading, spacing: 2) {
                    Text("YOU ASKED").sectionLabel()
                    Text(q).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .accessibilityElement(children: .combine)
            }
            if let d = e.data {
                BriefView(data: d, wide: wide, leadLabel: e.question == nil ? "What this is" : "Answer", thumbs: QuickThumbs(up: e.up) { link.thumb(e.id, $0) })
                if let b = d.backTo { Text("Back to \(b)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if let p = d.photos, !p.isEmpty { PhotoLines(notes: p) }
            }
            if let c = e.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: { link.keepChange($0) }) }
            if let error = e.error {
                Label(error, systemImage: "exclamationmark.triangle").font(Theme.callout).foregroundStyle(Theme.warning)
                Button("Try again") { link.retry(e.id) }.buttonStyle(SmallButtonStyle(primary: false))
            }
            if state.readsAloud == true { Text(ReadAloudNote.companion).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    // MARK: Brief me and Ask

    private var stops: [LinkStop] { state.stops ?? [] }
    private func brief(from s: LinkStop) { pick(nil); link.brief(from: s.id) }

    /// Tap for now; hold to choose how far back.
    private var bar: some View {
        HStack(spacing: 10) {
            Menu {
                Section("Brief me from") { ForEach(stops) { s in Button("\(s.id == "whole" ? "The start" : s.at.clock)  \(s.title)") { brief(from: s) } } }
            } label: {
                Text("Brief me").font(Theme.Pic.buttonWide).lineLimit(1).foregroundStyle(Theme.onButton).frame(maxWidth: .infinity, minHeight: 58)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.button)).contentShape(Rectangle())
            } primaryAction: { pick(nil); link.briefMe() }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).menuOrder(.fixed)
            .accessibilityHint("Briefs what's being said now. Hold to reach further back.")
            NoteThisButton { noteOpen = true; noteAsked = true; link.noteThis() }
            Button { question = ""; asking = true } label: {
                Text("Ask").font(Theme.Pic.buttonWide).lineLimit(1).foregroundStyle(Theme.ink).padding(.horizontal, wide ? 24 : 17).frame(minHeight: 58)
                    .floating(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).fixedSize().accessibilityLabel("Ask about this meeting")
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!state.listening || !linked || ending)
        .opacity(state.listening && linked && !ending ? 1 : 0.5)
    }

    private var noteCard: some View {
        NoteCard(item: items.first { $0.id == state.noteOn }, items: items, meeting: state.title, day: state.startedAt ?? Date(), writing: noteAsked || state.noteWriting == true, problem: state.noteProblem,
                 doing: NoteDoing(set: { link.setNote($0, $1) }, another: { noteAsked = true; link.noteThis($0) }, move: { link.moveNote($0, to: $1) },
                                  ask: { link.addNote(NotesPanel.stamped("Ask: " + $0)) }, retry: { noteAsked = true; link.noteThis() }),
                 column: wide, close: { noteOpen = false })
    }

    // MARK: Right

    private var right: some View {
        VStack(alignment: .leading, spacing: 12) {
            if noteOpen { ScrollView { noteCard }.scrollBounceBehavior(.basedOnSize).layoutPriority(1) } else {
                PicLabel("STILL OPEN")
                ScrollView { VStack(alignment: .leading, spacing: 14) { openRows(all: false) }.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize)
            }
            NotesHead { link.addFile(name: "Sketch.jpg", type: "public.jpeg", data: $0) }
            notes
        }
    }

    private var notes: some View {
        NotesPanel(notes: state.notes, add: { link.addNote($0) }, makeAction: { link.makeAction($0) }, made: state.made ?? [], titled: false)
    }

    @ViewBuilder private func openRows(all: Bool) -> some View {
        let open = (state.open ?? []).filter { !$0.answered }
        if open.isEmpty {
            Text(state.project == nil ? "Choose what this is about in the menu." : "Nothing from earlier meetings.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        ForEach(all ? open : Array(open.prefix(4))) { o in
            PicRow(title: o.text, detail: o.kind == "action" ? "Waiting on \(o.who.map(MeetingBrief.first) ?? "someone")" : o.who.map { "\(MeetingBrief.first($0)) can answer" } ?? o.since.map { "Since \(ShelfView.day($0))" } ?? "") {
                Button { link.setAnswered(o.text, true) } label: { PicBox().padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).padding(-10).accessibilityLabel("Answered: \(o.text)")
            } end: { EmptyView() }
            .contextMenu { if o.kind != "action" { Button("Add it to your notes") { link.addNote("Ask: " + o.text) } } }
        }
        if !all, open.count > 4 { Button("\(open.count - 4) more") { showOpen = true }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
        let done = (state.open ?? []).filter(\.answered)
        if all, !done.isEmpty {
            PicLabel("ANSWERED")
            ForEach(done) { o in
                HStack { Text(o.text).font(Theme.Pic.sub).strikethrough().foregroundStyle(Theme.inkSecondary); Spacer(); Button("Not answered") { link.setAnswered(o.text, false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
            }
        }
    }

    // MARK: What it's about, who's talking, photos and files

    private var tools: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    PicLabel("WHAT THIS IS ABOUT")
                    if let s = state.suggested { Button("Use \(s)") { link.setProject(s) }.buttonStyle(SmallButtonStyle(primary: true)) }
                    if let p = state.project {
                        Text("\(p)\((state.contextLine ?? "").isEmpty ? "" : ". \(state.contextLine ?? "")")").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    FlowButtons {
                        ForEach((state.choices ?? []).filter { $0 != state.project }, id: \.self) { c in Button(c) { link.setProject(c) }.buttonStyle(SmallButtonStyle(primary: false)) }
                        if state.project != nil { Button("No project") { link.setProject(nil) }.buttonStyle(SmallButtonStyle(primary: false)) }
                    }
                }
                .glassCard()
                if !(state.speakers ?? []).isEmpty {
                    VStack(alignment: .leading, spacing: 10) { PicLabel("WHO IS TALKING"); SpeakerRow(names: state.speakers ?? [], selected: state.talking ?? []) { link.speaker($0) } }.glassCard()
                }
                VStack(alignment: .leading, spacing: 10) {
                    PicLabel("PHOTOS AND FILES")
                    Text("They go with the next brief.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    AddButton(addPhoto: { link.addFile(name: "Photo.jpg", type: "public.jpeg", data: $0) }, addFile: { link.addFile(name: $0, type: $1, data: $2) }, waiting: 0, words: "Add a photo or file")
                }
                .glassCard()
            }
            .padding(18)
        }
    }

    // MARK: Ask

    private func askNow() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, asking else { return }
        link.ask(q, project: askProject && state.project != nil)
        asking = false
        pick(nil)
    }

    private var askSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ask about this meeting", text: $question, axis: .vertical).lineLimit(2...6).submitLabel(.send).focused($askTyping).returnSends($question, askNow)
                        .onAppear { askTyping = true }
                    if state.project != nil { Toggle("Include \(state.project ?? "the project")'s earlier meetings", isOn: $askProject) }
                } footer: {
                    Text("Your \(other) answers without stopping the recording. The answer shows here.")
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Ask")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { asking = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ask", action: askNow)
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
