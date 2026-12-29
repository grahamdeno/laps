import SwiftUI
import UniformTypeIdentifiers

// Who is talking, on screen (0.14, approved 2026-12-25): during a meeting, afterwards, and in Settings; and adding a transcript from Teams.

/// A voice's circle: initials, or a dashed question mark until it has a name.
struct VoiceFace: View {
    let label: String
    @ScaledMetric(relativeTo: .callout) private var size: CGFloat = 32

    var body: some View {
        let named = VoiceLabel.isNamed(label)
        Text(named ? label.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased() : "?")
            .font(Theme.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(named ? Theme.onAccent : Theme.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(named ? Theme.accent : Color.clear))
            .photo(of: named ? label : nil, side: size)
            .overlay(Circle().strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: named ? [] : [4, 3])))
            .accessibilityHidden(true)
    }

    static func words(_ l: String) -> String { VoiceLabel.isNamed(l) ? l : "New voice (\(l))" }
}

/// Names to choose for a voice, and one to type.
struct VoiceChoices: View {
    let names: [String]
    var later: (() -> Void)?
    let choose: (String) -> Void
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        FlowButtons {
            ForEach(names.prefix(6), id: \.self) { n in Button(n) { choose(n) }.buttonStyle(SmallButtonStyle(primary: false)) }
            Button("Someone else") { typed = ""; typing = true }.buttonStyle(SmallButtonStyle(primary: false))
            if let later { Button("Later", action: later).buttonStyle(SmallButtonStyle(primary: false)) }
        }
        .alert("Whose voice is it?", isPresented: $typing) {
            TextField("Name", text: $typed)
            Button("Save") { choose(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// On the live screen: the last things said and by whom, and "Who is this?" for a new voice. Nothing here stops the recording.
struct TalkingPanel: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    var wide = false

    var body: some View {
        let lines = session.talking
        let new = session.unnamedVoice
        VStack(alignment: .leading, spacing: 10) {
            if wide, !lines.isEmpty {
                Text("WHO IS TALKING").sectionLabel()
                ForEach(Array(lines.enumerated()), id: \.element.index) { i, l in line(l, last: i == lines.count - 1) }
            } else if !wide, new == nil, let l = lines.last(where: { !$0.who.isEmpty }) {
                line(l, last: true).lineLimit(1)
            }
            if let new {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Who is this?").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let l = lines.last(where: { $0.who == new.label }) {
                        Text("\u{201C}\(LiveMeetingView.tail(l.text, words: 14))\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                    }
                    VoiceChoices(names: Array(session.voiceChoices.prefix(wide ? 6 : 3)), later: { session.askAboutVoiceLater(new.label) }) { session.nameVoice(new.label, $0) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            }
        }
        .padding(wide ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if wide { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface) } }
    }

    private func line(_ l: VoiceLabel.Run, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VoiceFace(label: l.who.isEmpty ? "Voice 0" : l.who)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.who.isEmpty ? "Not sure who" : VoiceFace.words(l.who)).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                Text(LiveMeetingView.tail(l.text, words: 24)).font(Theme.callout).foregroundStyle(last ? Theme.ink : Theme.inkSecondary).lineLimit(wide ? 3 : 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A row that opens the naming page, on a meeting that has voices (or could have a Teams transcript).
struct VoicesRow: View {
    let meeting: Meeting
    @State private var showing = false

    var body: some View {
        let voices = meeting.voices ?? []
        let new = voices.filter { !$0.isNamed }.count
        if !voices.isEmpty {
            Button { showing = true } label: {
                PlaceRow(title: "Who was talking", detail: new == 0 ? NextStep.list(voices.prefix(4).map(\.label)) : new == 1 ? "1 voice has no name yet" : "\(new) voices have no name yet",
                         symbol: "person.wave.2", count: new == 0 ? nil : new)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showing) { VoiceNamesView(meetingID: meeting.id).sheetStyle() }
        }
    }
}

/// Who was talking in a finished meeting: a name for each voice, what each said, and whether to know them next time.
struct VoiceNamesView: View {
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var known = KnownVoices.shared
    @Environment(\.dismiss) private var dismiss
    @State private var changing: String?
    @State private var importing = false
    @State private var only: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let m = store.meeting(meetingID) {
                    VStack(alignment: .leading, spacing: 14) {
                        deskTitle("Who was talking?", "\((m.voices ?? []).count == 1 ? "1 voice" : "\((m.voices ?? []).count) voices"). Names go on the transcript, actions and decisions.")
                        DeskColumns { who(m); next(m) } right: { words(m) }
                    }
                    .padding(20)
                    .frame(maxWidth: 1000, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $importing) { TranscriptImportView(joining: meetingID).environmentObject(store).sheetStyle() }
        }
        #if os(macOS)
        .frame(minWidth: 780, minHeight: 620)
        #endif
    }

    private func who(_ m: Meeting) -> some View {
        DeskCard {
            ForEach(Array((m.voices ?? []).enumerated()), id: \.element.id) { i, v in
                if i > 0 { Divider().overlay(Theme.hairline) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        VoiceFace(label: v.label)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(VoiceFace.words(v.label)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(length(v.seconds) + (v.known == true ? ". Knew the voice." : "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        if v.isNamed {
                            Button(changing == v.label ? "Cancel" : "Change") { changing = changing == v.label ? nil : v.label }
                                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                                .accessibilityLabel("Change \(v.label)")
                        }
                    }
                    if let q = quote(v.label, m) { Text("\u{201C}\(q)\u{201D}").font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(3) }
                    if !v.isNamed || changing == v.label {
                        VoiceChoices(names: choices(m)) { store.nameVoice(v.label, $0, in: meetingID); changing = nil }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// For each named voice still in memory: know them next time.
    @ViewBuilder private func next(_ m: Meeting) -> some View {
        let able = (m.voices ?? []).filter { v in v.isNamed && VoiceMemory.shared.vector(v.label, in: meetingID) != nil }
        if AppSettings.knowVoices, !able.isEmpty {
            DeskCard(title: "KNOW THEM NEXT TIME") {
                ForEach(able) { v in
                    Toggle(isOn: Binding(get: { known.knows(v.label) }, set: { on in
                        if on, let x = VoiceMemory.shared.vector(v.label, in: meetingID) { known.learn(v.label, x) } else { known.forget(v.label) }
                    })) { Text(v.label == VoiceLabel.you ? "Your own voice" : v.label).font(Theme.callout).foregroundStyle(Theme.ink) }
                    .tint(Theme.switchOn).frame(minHeight: 44)
                }
                Text("Ask them first. It stays on your own devices, and you can turn it off here or in Settings, Meetings.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        Button { importing = true } label: { PlaceRow(title: "Have the Teams transcript?", detail: "It has everyone's name already", symbol: "doc.text") }.buttonStyle(.plain)
    }

    private func words(_ m: Meeting) -> some View {
        let runs = m.laps.flatMap { l in VoiceLabel.runs(l.threadPieces, l.said ?? []).map { (lap: l.id, run: $0) } }.filter { only == nil || $0.run.who == only }
        return DeskCard(title: "WHAT WAS SAID", trailing: AnyView(filter(m))) {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(runs.enumerated()), id: \.offset) { _, x in
                    HStack(alignment: .top, spacing: 10) {
                        VoiceFace(label: x.run.who.isEmpty ? "Voice 0" : x.run.who)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(x.run.who.isEmpty ? "Not sure who" : VoiceFace.words(x.run.who)).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                            ReadingText(x.run.text)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func filter(_ m: Meeting) -> some View {
        Menu {
            Button("Everyone") { only = nil }
            ForEach(m.voices ?? []) { v in Button(VoiceFace.words(v.label)) { only = v.label } }
        } label: { Text(only.map(VoiceFace.words) ?? "Everyone").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
    }

    private func choices(_ m: Meeting) -> [String] {
        let taken = Set((m.voices ?? []).map { KnowHow.plain($0.label) })
        let me = KnowHow.plain(AppSettings.userName)
        let list = MeetingFocus.speakerChoices(attendees: m.attendees ?? [], people: store.people, heard: []).filter { !taken.contains(KnowHow.plain($0)) && KnowHow.plain($0) != me }
        return (taken.contains("you") ? [] : [VoiceLabel.you]) + list
    }

    /// The voice's longest line, short enough to read at a glance.
    private func quote(_ label: String, _ m: Meeting) -> String? {
        var longest = ""
        for l in m.laps {
            for (piece, who) in zip(l.pieces ?? [], l.said ?? []) where who == label && piece.count > longest.count { longest = piece }
        }
        return longest.split(separator: " ").count > 3 ? LiveMeetingView.tail(longest, words: 18) : nil
    }

    private func length(_ s: Double) -> String { s < 60 ? "Under a minute" : Int((s / 60).rounded()) == 1 ? "1 minute" : "\(Int((s / 60).rounded())) minutes" }
}

// MARK: A transcript from Teams

struct TranscriptImportView: View {
    var joining: UUID?
    var added: ((UUID) -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var lines: [TranscriptFile.Line] = []
    @State private var title = ""
    @State private var when = Date()
    @State private var join: UUID?
    @State private var problem: String?

    /// Recorded here within half a day of it.
    private var near: [Meeting] {
        store.keptMeetings.filter { !$0.laps.isEmpty && (abs($0.startedAt.timeIntervalSince(when)) < 12 * 3600 || $0.id == joining) }.sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { Label(lines.isEmpty ? "Choose the file" : "Choose another file", systemImage: "doc.text").frame(minHeight: 32) }
                    if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
                } footer: {
                    Text("In Teams, open the meeting's transcript and download it as Word or .vtt. Your organization has to allow transcripts.")
                }
                if !lines.isEmpty {
                    let voices = TranscriptFile.voices(lines, me: AppSettings.userName)
                    Section(voices.count == 1 ? "1 person" : "\(voices.count) people") {
                        ForEach(voices.prefix(12)) { v in HStack(spacing: 12) { VoiceFace(label: v.label); Text(v.label).font(Theme.callout) } }
                        if voices.isEmpty { Text("This file has no names in it.").font(Theme.callout) }
                    }
                    Section {
                        Picker("Same meeting as", selection: $join) {
                            Text("A new meeting").tag(UUID?.none)
                            ForEach(near) { m in Text("\(m.title), \(ShelfView.day(m.startedAt))").tag(UUID?.some(m.id)) }
                        }
                        if join == nil {
                            TextField("Title", text: $title)
                            DatePicker("Started", selection: $when)
                        }
                    } footer: {
                        Text(join == nil ? "Jonas writes the summary as usual." : "Your recording keeps its briefs and notes. The words and names come from the transcript, and the summary is written again; the earlier one is kept.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Add a Teams transcript").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { add() }.disabled(lines.isEmpty) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "vtt") ?? .plainText, UTType(filenameExtension: "docx") ?? .data, .plainText, .data]) { read($0) }
            .onAppear {
                join = joining
                if let id = joining, let m = store.meeting(id) { when = m.startedAt }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }

    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 20_000_000 else { problem = "That file can't be read here."; return }
        guard let file = TeamsFile.read(data, name: url.lastPathComponent) else { lines = []; problem = "That isn't a transcript from Teams. In Teams, download it as Word or .vtt."; return }
        problem = nil
        let found = file.lines
        lines = found
        if title.isEmpty { title = file.title }
        guard joining == nil else { return }
        if let d = file.start { when = d; join = near.first { MeetingLibrary.key($0.title) == MeetingLibrary.key(title) }?.id; return }
        // A download's own date is close to when the call ended.
        if let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate { when = made.addingTimeInterval(-(found.last?.end ?? 0)) }
        join = near.first { MeetingLibrary.key($0.title) == MeetingLibrary.key(title) }?.id
    }

    private func add() {
        guard let id = store.addTranscript(lines, title: title.trimmingCharacters(in: .whitespacesAndNewlines), startedAt: when, joining: join) else { return }
        dismiss()
        added?(id)
    }
}

// MARK: Settings

struct VoicesSettings: View {
    @ObservedObject private var known = KnownVoices.shared
    @State private var tell = AppSettings.tellVoices
    @State private var know = AppSettings.knowVoices
    @State private var forgetting = false

    var body: some View {
        List {
            Section {
                Toggle("Tell voices apart", isOn: $tell).onChange(of: tell) { _, v in AppSettings.tellVoices = v }
                Toggle("Know people next time", isOn: $know).onChange(of: know) { _, v in AppSettings.knowVoices = v }
            } footer: {
                Text("Worked out on this \(Platform.deviceWord) while it records; needs iOS 26, iPadOS 26 or macOS 26. Only people you turn on, one by one, are known next time. It can be wrong: check names before you rely on them.")
            }
            Section("People Jonas knows by voice") {
                if known.people.isEmpty { Text("Nobody yet. After a meeting, open Who was talking.").foregroundStyle(Theme.inkSecondary) }
                ForEach(known.people.sorted { $0.name < $1.name }) { p in
                    HStack(spacing: 12) {
                        VoiceFace(label: p.name)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            Text("Turned on \(p.learnedAt.formatted(.dateTime.month(.abbreviated).day().year()))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Button("Forget") { known.forget(p.name) }.foregroundStyle(Theme.warning).buttonStyle(.plain).frame(minHeight: 44).accessibilityLabel("Forget \(p.name)")
                    }
                }
                if !known.people.isEmpty { Button("Forget every voice", role: .destructive) { forgetting = true } }
            }
            Section("What is kept") {
                Text("A set of numbers that describes a voice, not a recording. It's in your own iCloud Keychain, encrypted by Apple, and never goes to the AI, Google Drive or anyone else.")
            }
            Section("Credits") {
                Text("Voices are told apart with pyannote segmentation 3.0 (MIT License, Hervé Bredin and others) and WeSpeaker ResNet34-LM (Creative Commons Attribution 4.0), converted for Apple devices by Fluid Inference.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        .font(Theme.callout)
        .tint(Theme.switchOn)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Voices").inlineTitle()
        .onAppear { known.reload() }
        .confirmationDialog("Forget every voice?", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Forget every voice", role: .destructive) { known.forgetAll() }
        } message: { Text("On all your devices. Names already on meetings stay.") }
    }
}
