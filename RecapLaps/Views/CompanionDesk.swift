import SwiftUI

/// The iPad (or Mac) as the meeting desk while another device records (0.9.2): every brief so
/// far, the project and what's still open on it, notes, saving ideas for later, asking, adding photos and files, and
/// who's talking. Everything done here goes over the direct link to the recording device and lands in its meeting.
struct CompanionDesk: View {
    let state: LinkState
    @ObservedObject var link: DeviceLink
    @AppStorage("briefMode") private var modeRaw = BriefMode.understand.rawValue
    @State private var selected: UUID?
    @State private var asking = false
    @State private var question = ""
    @State private var askProject = true
    @State private var lastSeen: UUID?
    @State private var showNotes = false
    @State private var showOpen = false
    @State private var screenWidth: CGFloat = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private var wide: Bool { true }
    #endif

    private var entries: [LinkEntry] { state.entries ?? [] }
    private var shown: LinkEntry? { entries.first { $0.id == selected } ?? entries.last }
    /// Room for the timeline column beside the brief and the right column (Fable 0.9.2 #5).
    private var roomy: Bool { wide && screenWidth >= 1100 }
    /// A newer entry arrived since the reader went back to an earlier one.
    private var newWaiting: Bool { selected != nil && entries.last?.id != lastSeen }

    private func pick(_ id: UUID?) {
        selected = id
        lastSeen = entries.last?.id
    }

    private var rows: [TimelineRow] {
        let briefs = entries.map { e in
            TimelineRow(id: e.id, kind: e.question != nil ? .asked : .brief, at: e.at,
                        headline: e.question.map { "You asked: \($0)" } ?? (e.data?.headline ?? ""),
                        topics: e.data?.topics ?? [])
        }
        let notes = entries.flatMap { e in
            (e.notes ?? []).enumerated().map { i, n in TimelineRow(id: TimelineRow.noteID(e.id, i), kind: .note, at: e.at, headline: n) }
        }
        return (briefs + notes).sorted { $0.at < $1.at }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if roomy {
                BriefTimeline(rows: rows, selected: shown?.id, newWaiting: newWaiting,
                              select: { pick($0) }, latest: { pick(nil) })
                    .frame(width: 250)
            }
            center
            if wide { right.frame(width: 320) }
        }
        .padding(16)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .sheet(isPresented: $showNotes) {
            NavigationStack {
                NotesPanel(notes: state.notes, add: { link.addNote($0) }, makeAction: { link.makeAction($0) })
                    .padding(16)
                    .screenBackground()
                    .navigationTitle("Notes")
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showNotes = false } } }
            }
        }
        .sheet(isPresented: $showOpen) {
            NavigationStack {
                ScrollView { stillOpenCard }
                    .padding(16)
                    .screenBackground()
                    .navigationTitle("Still open")
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showOpen = false } } }
            }
        }
        .fileDrop { name, type, data in link.addFile(name: name, type: type, data: data) }
        .sheet(isPresented: $asking) { askSheet.sheetStyle() }
    }

    // MARK: Middle

    private var center: some View {
        VStack(alignment: .leading, spacing: 12) {
            if link.role != .joined {
                Label(link.problem ?? "Reconnecting to the recording device…", systemImage: "arrow.triangle.2.circlepath")
                    .font(Theme.callout).foregroundStyle(Theme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.updatesFrequently)
                if link.waitingCount > 0 {
                    Text("\(link.waitingCount) waiting to send when it's back.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            if let n = state.notice {
                Text(n).font(Theme.callout).foregroundStyle(Theme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if link.role == .joined, let p = link.problem {
                Text(p).font(Theme.callout).foregroundStyle(Theme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            projectLine
            if !roomy, entries.count > 1 {
                BriefDots(count: entries.count, index: entries.firstIndex { $0.id == shown?.id } ?? entries.count - 1,
                          newWaiting: newWaiting,
                          label: { i in entries.indices.contains(i) ? (entries[i].question ?? entries[i].data?.headline ?? "") : "" },
                          pick: { i in pick(entries.indices.contains(i) && i < entries.count - 1 ? entries[i].id : nil) },
                          latest: { pick(nil) }, list: { })
            }
            if !wide {
                HStack(spacing: 8) {
                    Button("Notes · \(state.notes.count)") { showNotes = true }.buttonStyle(SmallButtonStyle(primary: false))
                    if state.project != nil || !(state.open ?? []).isEmpty {
                        Button("Still open · \((state.open ?? []).filter { !$0.answered }.count)") { showOpen = true }
                            .buttonStyle(SmallButtonStyle(primary: false))
                    }
                    Spacer()
                }
            }
            HStack {
                Text(shown.map { $0.question != nil ? "You asked" : $0.at.formatted(date: .omitted, time: .shortened) } ?? state.label)
                    .font(Theme.heading()).foregroundStyle(Theme.ink)
                Spacer()
                Picker("Brief style", selection: $modeRaw) {
                    Text("Understand").tag(BriefMode.understand.rawValue)
                    Text("Catch up").tag(BriefMode.catchUp.rawValue)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ScrollView {
                if let e = shown, let b = e.data {
                    if let q = e.question { Text(q).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
                    BriefView(data: b, mode: e.question == nil ? (BriefMode(rawValue: modeRaw) ?? .understand) : .understand,
                              leadLabel: e.question == nil ? "What this is" : "Answer",
                              onSave: { link.save($0) }, saved: state.saved ?? [])
                } else if let b = state.brief {
                    BriefView(data: b, mode: BriefMode(rawValue: modeRaw) ?? .understand, onSave: { link.save($0) }, saved: state.saved ?? [])
                } else {
                    Text("Tap Brief me when you want to understand what's being said.")
                        .font(Theme.body).foregroundStyle(Theme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .opacity(state.working ? 0.5 : 1)
            if state.readsAloud == true {
                Text(ReadAloudNote.companion).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Label(state.listening ? "Hearing on the other device" : "Recording stopped",
                      systemImage: state.listening ? "dot.radiowaves.left.and.right" : "stop.circle")
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(state.listening ? Theme.live : Theme.warning)
                Text(state.hearing.isEmpty ? "…" : state.hearing).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            SpeakerRow(names: state.speakers ?? [], selected: state.talking ?? []) { link.speaker($0) }
            HStack(spacing: 8) {
                AddButton(addPhoto: { link.addFile(name: "Photo.jpg", type: "public.jpeg", data: $0) },
                          addFile: { link.addFile(name: $0, type: $1, data: $2) },
                          waiting: 0)
                    .frame(height: 64)
                Button { question = ""; asking = true } label: {
                    Label("Ask", systemImage: "bubble.left.and.text.bubble.right")
                        .font(Theme.body.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(width: 96, height: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surfaceRaised))
                }
                .buttonStyle(.plain)
                Button { pick(nil); link.briefMe() } label: {
                    Text(state.working ? "Writing…" : "Brief me")
                        .font(Theme.lapButton)
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.card)
                }
                .buttonStyle(.plain)
                .disabled(!state.listening || link.role != .joined)
                .accessibilityHint("Asks the recording device for a brief.")
            }
        }
    }

    @ViewBuilder private var projectLine: some View {
        if let s = state.suggested {
            HStack(spacing: 8) {
                Text("About \(s)?").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Button("Use this") { link.setProject(s) }.buttonStyle(SmallButtonStyle(primary: true))
                Menu("Change") { ForEach(state.choices ?? [], id: \.self) { c in Button(c) { link.setProject(c) } } }
                    .frame(minHeight: 44)
            }
        } else if state.project == nil {
            VStack(alignment: .leading, spacing: 4) {
                Text("WHAT'S THIS ABOUT?").sectionLabel()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(state.choices ?? [], id: \.self) { c in
                            Button(c) { link.setProject(c) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
            }
        } else {
            Menu {
                ForEach(state.choices ?? [], id: \.self) { c in Button(c) { link.setProject(c) } }
                Button("No project") { link.setProject(nil) }
            } label: {
                Text("\(state.project ?? "") · \((state.contextLine ?? "").isEmpty ? "Recent meetings go with briefs" : state.contextLine ?? "")")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
    }

    // MARK: Right

    private var right: some View {
        VStack(spacing: 12) {
            if !(state.open ?? []).isEmpty || state.project != nil {
                ScrollView { stillOpenCard }
                .frame(maxHeight: 320)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            }
            NotesPanel(notes: state.notes, add: { link.addNote($0) }, makeAction: { link.makeAction($0) })
        }
    }

    private var stillOpenCard: some View {
        let open = state.open ?? []
        return Group {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("STILL OPEN\(state.project.map { " · \($0.uppercased())" } ?? "")").sectionLabel()
                        if open.isEmpty {
                            Text("Nothing open from earlier meetings.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(open.filter { !$0.answered } + open.filter(\.answered)) { o in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(o.text).font(Theme.callout).foregroundStyle(o.answered ? Theme.inkSecondary : Theme.ink)
                                    .strikethrough(o.answered, color: Theme.accentText)
                                FlowButtons {
                                    Button(o.answered ? "Not answered" : "Answered") { link.setAnswered(o.text, !o.answered) }
                                        .buttonStyle(SmallButtonStyle(primary: !o.answered))
                                    if !o.answered, o.kind != "action" {
                                        Button("Ask it") { link.addNote("Ask: " + o.text) }.buttonStyle(SmallButtonStyle(primary: false))
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
        }
    }

    // MARK: Ask

    private var askSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ask about this meeting", text: $question, axis: .vertical).lineLimit(2...6)
                    if state.project != nil { Toggle("Include \(state.project ?? "the project")'s earlier meetings", isOn: $askProject) }
                } footer: {
                    Text("Answered on the recording device without stopping it; the answer shows here as You asked.")
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Ask")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { asking = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ask") {
                        link.ask(question.trimmingCharacters(in: .whitespacesAndNewlines), project: askProject && state.project != nil)
                        asking = false
                        pick(nil)
                    }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
