import SwiftUI
import UniformTypeIdentifiers

/// Bringing in old meetings (0.30, approved 2026-12-27): the list, the long ones to check, then reading them into projects, or not.
struct OldMeetingsView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var picking = false
    @State private var plans: [OldPlan] = []
    @State private var source = ""
    @State private var problem: String?
    @State private var reading = false
    @State private var checking: String?
    @State private var added: Int?
    /// How many were in Jonas before, and the names of the new ones (0.62.1).
    @State private var had = 0
    @State private var names: [String] = []
    @State private var have: Set<String> = []
    @State private var showHave = false
    @State private var allLong = false
    /// Files from Teams (0.52): their dates first, then who is in them.
    @State private var files: [TeamsFile] = []
    @State private var found: [FoundPerson] = []
    @State private var asking = false
    /// Voices without a name in them (0.60): what the user said, and which they left.
    @State private var voices: [ImportVoices.One] = []
    @State private var called: [String: String] = [:]
    @State private var left: Set<String> = []
    @State private var whyVoice: String?
    @State private var saidNo = 0

    var body: some View {
        ScrollView {
            Group {
                if !files.isEmpty { teams } else if plans.isEmpty, added == nil { choose.frame(maxWidth: 640, alignment: .leading) } else if wide, plans.isEmpty { VStack(alignment: .leading, spacing: 14) { side }.frame(maxWidth: 640, alignment: .leading) } else if wide {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 14) { list }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 14) { side }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) { if added != nil || checking != nil { side } else { list } }
                }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, UTType(filenameExtension: "docx") ?? .data, UTType(filenameExtension: "vtt") ?? .plainText, .plainText, .data], allowsMultipleSelection: true) { read($0) }
        .task {
            if Demo.isOn, Demo.screen.hasPrefix("oldmeetings"), plans.isEmpty { demo() }
            if Demo.isOn, Demo.screen.hasPrefix("p-teams"), files.isEmpty { files = Demo.screen == "p-teams-voices" ? Demo.voiceFiles : Demo.teamsFiles; found = people(files); asking = Demo.screen == "p-teams-people" || Demo.screen == "p-teams-voices" }
        }
        .task(id: voiceKey) { await lookForVoices() }
    }

    /// What the list leads to: a long one to look at, or what's next once they're in. Beside the list on iPad and Mac.
    @ViewBuilder private var side: some View {
        if let added { OldMeetingsDone(added: added, had: had, names: names, push: push) } else if let id = checking, let i = plans.firstIndex(where: { $0.id == id }) {
            OldSplitView(plan: $plans[i]) { withAnimation { checking = wide ? plans.first { $0.toCheck && !$0.checked }?.id : nil } }
        } else {
            Text("Choose Check beside a long one to see where it could be split.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(.top, 60)
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 16) {
        deskTitle("Bring in old meetings", "From Teams, Plaud or another recorder")
        Text("Word or .vtt transcripts from Teams, as many as you like, or the file from another recorder. Nothing is added until you've looked it over, and one Undo takes them all out again.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        if reading { HStack(spacing: 10) { ProgressView().tint(Theme.accentText); Text("Reading it\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } } else {
            Button { picking = true } label: { Label("Choose files", systemImage: "doc").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
        }
        if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        Text("They stay on your devices, like meetings recorded here. Photos of people are never sent to the AI or Google Drive. Splitting long recordings uses your calendar, on this \(Platform.deviceWord).").font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        OldReadCard()
        }
    }

    @ViewBuilder private var list: some View {
        let fresh = plans.filter { !have.contains($0.id) }, known = plans.filter { have.contains($0.id) }
        let check = fresh.filter(\.toCheck), rest = fresh.filter { !$0.toCheck }
        deskTitle(added != nil ? "\(plans.count) old meetings" : known.isEmpty ? "\(plans.count) new" : fresh.isEmpty ? "Nothing new in here" : "\(fresh.count) new", span)
        if !known.isEmpty, added == nil {
            DeskCard(title: "ALREADY IN JONAS, LEFT OUT \u{00B7} \(known.count)") {
                ForEach(showHave ? known : Array(known.prefix(3))) { p in
                    Divider().overlay(Theme.hairline)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.recording.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(ShelfView.day(p.recording.start)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                if known.count > 3, !showHave { Button("Show \(known.count - 3) more") { withAnimation { showHave = true } }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
        }
        if !check.isEmpty, added == nil {
            DeskCard(title: "LONG ONES TO CHECK · \(check.filter { !$0.checked }.count)") {
                ForEach(allLong ? check : Array(check.prefix(6))) { p in
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.recording.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                            Text("\(ShelfView.day(p.recording.start)), \(Self.length(p.recording.seconds)). " + Self.guess(p))
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        Button(p.checked ? "Change" : "Check") { withAnimation { checking = p.id } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Check \(p.recording.title)")
                    }
                }
                if check.count > 6, !allLong { Button("Show \(check.count - 6) more") { withAnimation { allLong = true } }.buttonStyle(SmallButtonStyle(primary: false)) }
                Text("Any you don't check go in as suggested.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        let shown = added == nil ? rest : fresh.sorted { $0.recording.start > $1.recording.start }
        if !shown.isEmpty {
            DeskCard(title: added == nil ? "READY · \(rest.count)" : "MONTHS") {
                ForEach(months(shown), id: \.name) { m in
                    Divider().overlay(Theme.hairline)
                    let on = m.ids.allSatisfy { id in plans.first { $0.id == id }?.on == true }
                    Button { set(m.ids, !on) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(m.ids.count == 1 ? "1 meeting" : "\(m.ids.count) meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(added != nil).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        if added == nil {
            let n = fresh.filter(\.on).count
            Button { bring() } label: { Text(n == 0 ? "Nothing to bring in" : "Bring in \(n) new").frame(maxWidth: wide ? nil : .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(n == 0)
        }
    }

    private var span: String {
        let d = plans.map(\.recording.start)
        guard let a = d.min(), let b = d.max() else { return "" }
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "From \(source), \(a.formatted(f)) to \(b.formatted(f))"
    }

    static func guess(_ p: OldPlan) -> String {
        let n = p.meetingCount
        if !p.on || n == 0 { return "Left out" }
        if p.checked { return n == 1 ? "One meeting" : "\(n) meetings" }
        return (n == 1 ? "Looks like one" : "Looks like \(n) meetings") + (p.parts.contains { !$0.on } ? ", then the recorder was left on" : "")
    }

    static func length(_ s: Double) -> String {
        let m = Int((s / 60).rounded())
        let hours: Int = m / 60, left: Int = m % 60
        if hours == 0 { return "\(m) min" }
        return left == 0 ? "\(hours) h" : "\(hours) h \(left) min"
    }

    private func months(_ list: [OldPlan]) -> [(name: String, ids: [String])] {
        var out: [(name: String, ids: [String])] = []
        for p in list {
            let n = p.recording.start.formatted(.dateTime.month(.wide).year())
            if let i = out.firstIndex(where: { $0.name == n }) { out[i].ids.append(p.id) } else { out.append((n, [p.id])) }
        }
        return out
    }

    private func set(_ ids: [String], _ on: Bool) { for i in plans.indices where ids.contains(plans[i].id) { plans[i].on = on } }

    private func read(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, !urls.isEmpty else { return }
        reading = true
        problem = nil
        Task {
            var got: [TeamsFile] = [], odd: [String] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource(), name = url.lastPathComponent
                let data = await Task.detached { try? Data(contentsOf: url) }.value ?? Data()
                if scoped { url.stopAccessingSecurityScopedResource() }
                if data.first(where: { $0 > 32 }) == 0x7B { await take(data); if !plans.isEmpty { reading = false; return }; continue }
                if let f = await Task.detached(priority: .userInitiated, operation: { TeamsFile.read(data, name: name) }).value { if !got.contains(where: { $0.id == f.id }) { got.append(f) } } else { odd.append(name) }
            }
            if !odd.isEmpty { problem = "\(NextStep.list(odd)) \(odd.count == 1 ? "isn't a transcript" : "aren't transcripts") Jonas can read. In Teams, download it as Word or .vtt." }
            files = got.map(timed)
            found = people(files)
            reading = false
        }
    }

    /// The calendar knows the hour when only the day was said.
    private func timed(_ f: TeamsFile) -> TeamsFile {
        guard case .heard = f.when, let d = f.start else { return f }
        var f = f
        let day = Calendar.current.startOfDay(for: d), key = MeetingLibrary.key(f.title)
        if let e = CalendarReminders.shared.meetings(from: day, to: day.addingTimeInterval(86_400)).first(where: { MeetingLibrary.key($0.title) == key }) { f.start = e.start }
        return f
    }

    private func people(_ files: [TeamsFile]) -> [FoundPerson] { FoundPerson.all(files, listed: store.people.map(\.name), me: MeetingFocus.matchPerson(AppSettings.userName, people: store.people)?.name ?? AppSettings.userName) }

    // MARK: From Teams

    @ViewBuilder private var teams: some View {
        if wide {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(count, "From Teams")
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 14) { TeamsDates(files: $files, already: already); if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }; bringTeams }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 14) { voicesCard; whyCard; TeamsPeople(found: $found); photoNote }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if asking {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(found.count == 1 ? "1 person" : "\(found.count) people", openVoices.isEmpty ? nil : openVoices.count == 1 ? "1 voice needs a name" : "\(openVoices.count) voices need a name")
                voicesCard
                TeamsPeople(found: $found)
                photoNote
                bringTeams
                Button("Back to the dates") { withAnimation { asking = false } }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(count, "From Teams")
                TeamsDates(files: $files, already: already)
                if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
                if found.isEmpty, voices.isEmpty { bringTeams } else {
                    Button { withAnimation { asking = true } } label: { Text("Next: who\u{2019}s in them").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(files.contains { $0.start == nil })
                    if files.contains(where: { $0.start == nil }) { Text("Set the missing dates first.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
            }
        }
    }

    /// "3 new, 2 you already have".
    private var count: String {
        let old = files.filter { already($0) }.count, new = files.count - old
        return old == 0 ? "\(new) new" : new == 0 ? (old == 1 ? "You already have it" : "You already have all \(old)") : "\(new) new, \(old) you already have"
    }

    private var photoNote: some View {
        Text("Photos stay on your devices and in your iCloud. Never sent to the AI or Google Drive.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private var bringTeams: some View {
        let missing = files.filter { $0.start == nil }.count, fresh = files.filter { !already($0) }.count
        return VStack(alignment: .leading, spacing: 8) {
            Button { bringInTeams() } label: { Text(fresh == 0 ? "Add only names and photos" : "Bring in \(fresh) new").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(missing > 0)
            if missing > 0 { Text(missing == 1 ? "One needs its date first." : "\(missing) need their dates first.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
    }

    /// In Jonas already, recorded here or brought in before: its names and photos can still be added.
    private func already(_ f: TeamsFile) -> Bool {
        store.keptMeetings.contains { f.isSame(as: $0) }
    }

    private func bringInTeams() {
        source = "Teams"
        let names = Dictionary(found.map { ($0.said, $0.known == .me ? AppSettings.userName : $0.name) }, uniquingKeysWith: { a, _ in a })
        let made = files.filter { !already($0) }.compactMap { $0.recording(names: named($0, names)) }.map { r in OldPlan(recording: r, parts: [.init(title: r.title, from: 0, to: r.seconds)], checked: true) }
        var ids: [UUID] = []
        had = files.count - made.count
        UndoCenter.shared.together(made.isEmpty ? "Added people from Teams" : "Brought in \(made.count) from Teams") {
            ids = store.bringIn(made, from: source)
            let on = found.filter(\.on), new = on.filter { $0.known == .new }
            if !new.isEmpty { store.addPeople(new.map { .init(name: $0.name) }) }
            // A first name nobody was chosen for keeps no photo: it could be anyone's.
            for p in on where p.known != .firstOnly || p.chosen != nil { if let d = p.photo { PersonPhotos.shared.set(d, for: p.known == .me ? AppSettings.userName : p.name) } }
        }
        plans = made
        files = []
        finish(ids)
        TubeDrums.play(.done)
    }

    // MARK: Voices without a name (0.60, drawing 56)

    private var voiceKey: String { files.map { "\($0.id)\($0.start?.timeIntervalSince1970 ?? 0)\($0.title)" }.joined() + found.map { $0.chosen ?? "" }.joined(separator: ",") + "\(called.count)|\(saidNo)" }
    private var openVoices: [ImportVoices.One] { voices.filter { !left.contains($0.id) } }

    /// What the user called each "Speaker 2" of this file, with the names it has.
    private func named(_ f: TeamsFile, _ names: [String: String]) -> [String: String] {
        var out = names
        for who in f.people { if let n = called[ImportVoices.id(f, OldPlan.voice(who))] { out[who] = n == VoiceLabel.you && !AppSettings.userName.isEmpty ? AppSettings.userName : n } }
        return out
    }

    private func lookForVoices() async {
        let new = files.filter { !already($0) }
        guard new.contains(where: { $0.people.contains { !VoiceLabel.isNamed(OldPlan.voice($0)) } }) else { voices = []; return }
        let names = Dictionary(found.map { ($0.said, $0.known == .me ? AppSettings.userName : $0.name) }, uniquingKeysWith: { a, _ in a }), me = AppSettings.userName
        var made: [(file: TeamsFile, meeting: Meeting)] = [], refused: [UUID: [String: Set<String>]] = [:]
        for f in new {
            guard let r = f.recording(names: named(f, names)), let m = OldPlan(recording: r, parts: [.init(title: r.title, from: 0, to: r.seconds)], checked: true).meetings(from: "Teams", me: me).first else { continue }
            made.append((file: f, meeting: m))
            for v in m.voices ?? [] { refused[m.id, default: [:]][v.label] = VoiceNo.names(m.id, v.label) }
        }
        let all = store.keptMeetings, people = store.people.map(\.name)
        let these = made, no = refused
        // Off the main thread: every word of every file.
        let got = await Task.detached(priority: .userInitiated) { ImportVoices.all(these, kept: all, people: people, me: me, no: no) }.value
        if !Task.isCancelled { voices = got }
    }

    @ViewBuilder private var voicesCard: some View {
        let open = openVoices
        if !open.isEmpty {
            DeskCard(title: open.count == 1 ? "1 VOICE NEEDS A NAME" : "\(open.count) VOICES NEED A NAME") {
                ForEach(Array(open.prefix(ImportVoices.most).enumerated()), id: \.element.id) { i, v in
                    if i > 0 { Divider().overlay(Theme.hairline) }
                    UnnamedVoiceRow(voice: v.voice, place: v.place, quote: v.meeting.quote(v.voice.label), guess: v.guess, names: v.names.isEmpty ? store.voiceChoices(v.meeting, for: v.voice.label) : v.names + store.voiceChoices(v.meeting, for: v.voice.label).filter { !v.names.contains($0) },
                                    reasons: v.guess == nil ? v.reasons : [:], why: why(v), skip: { withAnimation { _ = left.insert(v.id) } }, refuse: { refuse(v, $0) }) { call(v, $0) }
                }
                Text(open.count > ImportVoices.most ? "The other \(open.count - ImportVoices.most), and any you skip, come in as \u{201C}Voice 1\u{201D}. You can name them later." : "Any you skip come in as \u{201C}Voice 1\u{201D}. You can name them later.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// iPad and Mac: the words behind the guess, under the voices.
    @ViewBuilder private var whyCard: some View {
        if let v = openVoices.first(where: { $0.id == whyVoice }), let g = v.guess {
            DeskCard(title: "WHY I THINK IT\u{2019}S \(VoiceGuess.first(g.name).uppercased())") { VoiceProof(guess: g, lines: v.meeting.voiceLines) }
        }
    }

    private func why(_ v: ImportVoices.One) -> UnnamedVoiceRow.Why {
        guard let g = v.guess else { return .hidden }
        if wide { return whyVoice == v.id ? .hidden : .beside { withAnimation { whyVoice = v.id } } }
        return .page(WhyVoice(meetingID: v.meeting.id, guess: g, meeting: v.meeting, yes: { call(v, $0) }, no: { saidNo += 1 }))
    }

    private func call(_ v: ImportVoices.One, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        withAnimation { called[v.id] = n; voices.removeAll { $0.id == v.id } }
        Platform.announce("That\u{2019}s \(VoiceFace.short(n))")
    }
    private func refuse(_ v: ImportVoices.One, _ g: VoiceGuess) { VoiceNo.add(g, v.meeting.id); saidNo += 1 }

    private func take(_ data: Data) async {
        do {
            let file = try await Task.detached(priority: .userInitiated) { try OldMeetingsFile.read(data) }.value
            let starts = file.meetings.map(\.start)
            let events = starts.isEmpty ? [] : CalendarReminders.shared.meetings(from: starts.min()!.addingTimeInterval(-3600), to: starts.max()!.addingTimeInterval(12 * 3600))
            source = file.from
            plans = await Task.detached(priority: .userInitiated) {
                file.meetings.map { r in OldPlan.plan(r, calendar: events.filter { abs($0.start.timeIntervalSince(r.start)) < 12 * 3600 }) }
            }.value
            have = store.haveAlready(plans)
            for i in plans.indices where have.contains(plans[i].id) { plans[i].on = false }
            if wide { checking = plans.first { $0.toCheck && !have.contains($0.id) }?.id }
        } catch { problem = OldMeetingsFile.words(error) }
    }

    private func bring() {
        had = have.count
        finish(store.bringIn(plans, from: source))
        checking = nil
        TubeDrums.play(.done)
    }

    private func finish(_ ids: [UUID]) {
        names = ids.compactMap { store.meeting($0) }.sorted { $0.startedAt > $1.startedAt }.map { "\($0.title), \(ShelfView.day($0.startedAt))" }
        added = ids.count
    }

    private func demo() {
        source = "Plaud"
        plans = Demo.oldRecordings.map { OldPlan.plan($0) }
        if wide || Demo.screen == "oldmeetings-split" { checking = plans.first { $0.parts.count > 1 }?.id }
        if Demo.screen == "oldmeetings-done" { bring() }
    }
}

/// Each file with its day: what it says, what was heard in it, or a question.
struct TeamsDates: View {
    @Binding var files: [TeamsFile]
    let already: (TeamsFile) -> Bool
    @State private var setting: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PicLabel(files.count == 1 ? "1 FILE" : "\(files.count) FILES")
            ForEach(Array(files.enumerated()), id: \.element.id) { i, f in
                PicRow(title: f.title, detail: detail(f), warn: f.start == nil, first: i == 0, mark: { EmptyView() }, end: {
                    Button(f.start == nil ? "Set date" : "Change") { withAnimation { setting = setting == f.id ? nil : f.id } }
                        .font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44).accessibilityLabel("\(f.start == nil ? "Set" : "Change") the date of \(f.title)")
                })
                if setting == f.id {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Text("Name").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
                            TextField("Name", text: $files[i].title).textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 12).frame(minHeight: 44)
                                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
                        }
                        DatePicker("Started", selection: Binding(get: { files[i].start ?? Date() }, set: { files[i].start = $0; files[i].when = .byUser }), in: ...Date()).font(Theme.Pic.plain)
                        Button("That\u{2019}s it") {
                            if files[i].start == nil { files[i].start = Date() }
                            files[i].when = .byUser
                            withAnimation { setting = nil }
                        }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func detail(_ f: TeamsFile) -> String {
        guard let d = f.start else { return "When was this? The file doesn\u{2019}t say." }
        var day = d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        if case .heard = f.when {} else { day += ", " + d.formatted(date: .omitted, time: .shortened) }
        var out = (already(f) ? "You already have this. " : "New. ") + "\(day). \(OldMeetingsView.length(f.seconds)), \(f.people.count == 1 ? "1 person" : "\(f.people.count) people")"
        if case .heard(let w) = f.when { out += "\nThey said \u{201C}\(w)\u{201D}" }
        if already(f) { out += "\nIt won\u{2019}t be added twice. Only names and photos are." }
        return out
    }
}

/// Everyone in the files. Nothing about a person is kept until the user brings them in.
struct TeamsPeople: View {
    @Binding var found: [FoundPerson]
    @EnvironmentObject private var store: MeetingStore
    @State private var choosing: FoundPerson?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PicLabel("WHO\u{2019}S IN THEM")
            ForEach(Array(found.enumerated()), id: \.element.id) { i, p in
                let ask = p.known == .firstOnly
                Button { if ask { choosing = p } else { found[i].on.toggle() } } label: {
                    PicRow(title: ask && p.chosen == nil ? "\u{201C}\(p.said)\u{201D}" : p.name, detail: detail(p), warn: ask && p.chosen == nil, first: i == 0, mark: { FoundFace(person: p) }, end: {
                        if ask { Text(p.chosen == nil ? "Choose" : "Change").font(Theme.Pic.button).foregroundStyle(Theme.link) } else {
                            Image(systemName: p.on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(p.on ? Theme.link : Theme.inkSecondary)
                        }
                    })
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(!ask && p.on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        .sheet(item: $choosing) { p in
            WhoIsThis(person: p) { name in
                if let i = found.firstIndex(where: { $0.id == p.id }) { found[i].chosen = name }
                choosing = nil
            }
            .environmentObject(store).presentationDetents([.medium, .large]).sheetStyle()
        }
    }

    private func detail(_ p: FoundPerson) -> String {
        let photo = p.photo != nil
        if !p.on { return "Left as it is" }
        switch p.known {
        case .me: return photo ? "You. Adds your photo" : "You. No photo in the file"
        case .listed: return photo ? "In People. Adds the photo" : "In People. No photo in the file"
        case .new: return photo ? "New. Adds the name and photo" : "New. Adds the name"
        case .firstOnly: return p.chosen == nil ? "First name only. Who is this?" : "\u{201C}\(p.said)\u{201D} in the file"
        }
    }
}

private struct FoundFace: View {
    let person: FoundPerson
    var body: some View {
        if let d = person.photo, let i = PhotoThumb.image(d) { i.resizable().scaledToFill().frame(width: 38, height: 38).clipShape(Circle()).accessibilityHidden(true) } else {
            PicFace(name: person.known == .firstOnly && person.chosen == nil ? nil : person.name)
        }
    }
}

struct WhoIsThis: View {
    let person: FoundPerson
    let choose: (String?) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var typed = ""
    @State private var typing = false

    var body: some View {
        let list = FoundPerson.choices(person.said, store.everyone)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle("Who is \u{201C}\(person.said)\u{201D}?")
                Text("Speaks \(person.turns == 1 ? "once" : "\(person.turns) times") in \(person.file): \u{201C}\(person.sample.prefix(120))\u{201D}").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if !list.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(list.enumerated()), id: \.element) { i, n in
                            Button { choose(n) } label: {
                                PicRow(title: GoesBy.shown(n), detail: store.people.first { $0.name == n }?.role ?? "", first: i == 0, mark: { PicFace(name: n) }, end: { Text("This one").font(Theme.Pic.button).foregroundStyle(Theme.link) }).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    .glassCard()
                }
                if typing {
                    HStack {
                        TextField("First and last name", text: $typed).textFieldStyle(.plain).font(Theme.Pic.plain).frame(minHeight: 44).onSubmit(use)
                        Button("Use it", action: use).buttonStyle(SmallButtonStyle(primary: true)).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else { Button { typing = true } label: { Text("Someone else").frame(maxWidth: .infinity) }.buttonStyle(SecondaryButtonStyle()) }
                Button("Leave it as \(person.said)") { choose(nil) }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20)
        }
        .screenBackground()
    }

    private func use() {
        let n = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { choose(n) }
    }
}

/// The people in a meeting, as overlapping circles under its name.
struct MeetingFaces: View {
    let names: [String]
    @Environment(\.openPerson) private var openPerson
    var body: some View {
        HStack(spacing: -8) {
            ForEach(names.prefix(6), id: \.self) { n in PicFace(name: n == VoiceLabel.you ? "Me" : n).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2)) }
            if names.count > 6 { Text("+\(names.count - 6)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).padding(.leading, 14) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(NextStep.list(names))
    }
}

/// What was said, with who said it, on a meeting that has names: the start, and all of it a tap away.
struct SaidCard: View {
    let meeting: Meeting
    @State private var all = false
    static func has(_ m: Meeting) -> Bool { m.laps.contains { ($0.said ?? []).contains { !$0.isEmpty } } }
    var body: some View {
        let runs = meeting.laps.flatMap { l in VoiceLabel.runs(l.threadPieces, l.said ?? []).map { (at: l.startedAt, run: $0) } }.filter { !$0.run.who.isEmpty }
        if !runs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PicLabel("WHAT WAS SAID")
                ForEach(Array(runs.prefix(4).enumerated()), id: \.offset) { _, x in
                    HStack(alignment: .top, spacing: 12) {
                        PicFace(name: x.run.who == VoiceLabel.you ? "Me" : VoiceLabel.isNamed(x.run.who) ? x.run.who : nil)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(VoiceFace.words(x.run.who)).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink)
                            Text(x.run.text).font(Theme.Pic.plain).foregroundStyle(Theme.ink).lineLimit(3)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if runs.count > 4 { Button("All of it") { all = true }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            .sheet(isPresented: $all) { VoiceNamesView(meetingID: meeting.id).sheetStyle() }
        }
    }
}

/// One long recording: where it's cut, and why. Cuts come out with Join.
struct OldSplitView: View {
    @Binding var plan: OldPlan
    let done: () -> Void
    @State private var renaming: UUID?
    @State private var typed = ""

    var body: some View {
        let n = plan.parts.filter(\.on).count
        deskTitle(n == 1 ? "One meeting" : "One recording, \(n) meetings?", when(0, plan.recording.seconds, day: true))
        GeometryReader { g in
            let all = max(plan.parts.last?.to ?? 1, 1)
            ZStack(alignment: .leading) {
                ForEach(Array(plan.parts.enumerated()), id: \.element.id) { i, p in
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.accentText.opacity(!p.on ? 0.08 : i % 2 == 0 ? 0.3 : 0.48))
                        .frame(width: max(6, CGFloat((p.to - p.from) / all) * g.size.width - 6), height: 44).offset(x: CGFloat(p.from / all) * g.size.width + 3)
                    if i > 0 {
                        let middle: Double = (plan.parts[i - 1].to + p.from) / 2
                        Capsule().fill(Theme.accentText).frame(width: 3, height: 62).offset(x: CGFloat(middle / all) * g.size.width)
                    }
                }
            }
        }
        .frame(height: 62).accessibilityHidden(true)
        ForEach(Array(plan.parts.enumerated()), id: \.element.id) { i, p in
            if i > 0 {
                HStack {
                    Text(p.why).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Join") { withAnimation { plan.join(p.id) } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Join \(p.title) with the one before")
                }
                .padding(.horizontal, 4)
            }
            DeskCard {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.on ? p.title : "The recorder was left on").font(Theme.heading()).foregroundStyle(p.on ? Theme.ink : Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                        Text(when(p.from, p.to) + (p.on ? "" : ". Stays out")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 8)
                    if plan.parts.count > 1 {
                        Button(p.on ? "Leave out" : "Keep it") { withAnimation { plan.parts[i].on.toggle() } }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("\(p.on ? "Leave out" : "Keep") \(when(p.from, p.to))")
                    }
                    if p.on { Button("Rename") { typed = p.title; renaming = p.id }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44) }
                }
                Text(opening(p)).font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            }
        }
        Button { plan.checked = true; done() } label: { Text(n == 1 ? "Yes, one meeting" : "Yes, \(n) meetings").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(n == 0)
        if plan.parts.count > 1 { Button { plan.keepWhole(); plan.checked = true; done() } label: { Text("Keep it as one").frame(maxWidth: .infinity) }.buttonStyle(SecondaryButtonStyle()) }
        Button(plan.on ? "Leave this one out" : "Bring this one in") { plan.on.toggle(); plan.checked = true; done() }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            .alert("Name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $typed)
                Button("Save") {
                    let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let i = plan.parts.firstIndex(where: { $0.id == renaming }), !t.isEmpty { plan.parts[i].title = t }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
    }

    /// The first words said, to tell the parts apart.
    private func opening(_ p: OldPlan.Part) -> String {
        "\u{201C}" + plan.recording.speech.filter { $0.s >= p.from - 0.5 && $0.s < p.to }.prefix(3).map(\.t).joined(separator: " ").prefix(140) + "\u{201D}"
    }

    private func when(_ a: Double, _ b: Double, day: Bool = false) -> String {
        let s = plan.recording.start, t = Date.FormatStyle.dateTime.hour().minute()
        return (day ? s.formatted(.dateTime.month(.abbreviated).day()) + ", " : "") + "\(s.addingTimeInterval(a).formatted(t)) to \(s.addingTimeInterval(b).formatted(t))"
    }
}

/// They're in: what works now, and reading them into projects when the user wants it.
struct OldMeetingsDone: View {
    let added: Int
    var had = 0
    var names: [String] = []
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        deskTitle(added == 0 ? "They were in already" : added == 1 ? "1 meeting added" : "\(added) meetings added", had == 0 ? (added == 0 ? "Nothing was added twice." : "Everything worked. Each is on the day it happened.") : "\(had) \(had == 1 ? "was" : "were") in Jonas already, so nothing was added twice.")
        if !names.isEmpty {
            DeskCard(title: "ADDED \u{00B7} \(names.count)") {
                ForEach(Array(names.prefix(6).enumerated()), id: \.offset) { _, n in
                    Divider().overlay(Theme.hairline)
                    Label(n, systemImage: "checkmark").font(Theme.callout).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }
                if names.count > 6 { Text("And \(names.count - 6) more").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
        }
        DeskCard(title: "YOU CAN ALREADY") {
            Divider().overlay(Theme.hairline)
            Text("Search and ask about them").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44)
            Divider().overlay(Theme.hairline)
            Button { push(.allMeetings) } label: {
                HStack { Text("See them in Meetings").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText); Spacer() }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            let unnamed = store.activeMeetings.reduce(0) { $0 + ($1.cameFrom == nil ? 0 : UnnamedVoices.open($1).count) }
            if unnamed > 0 {
                Divider().overlay(Theme.hairline)
                Button { push(.voices) } label: {
                    HStack { Text(unnamed == 1 ? "Name 1 voice" : "Name \(unnamed) voices").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText); Spacer() }.frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        OldReadCard()
    }
}

struct OldReadCard: View {
    @State private var off: Set<String> = []
    @State private var later = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var reader = OldMeetingReader.shared

    var body: some View {
        let groups = store.unreadOld, ids = groups.filter { !off.contains($0.project) }.flatMap(\.ids)
        if reader.isReading {
            DeskCard(title: "READING THEM INTO YOUR PROJECTS") {
                ProgressView(value: Double(reader.done), total: Double(max(reader.total, 1))).tint(Theme.line)
                Text("\(reader.done) of \(reader.total). Keep Jonas open; you can use it meanwhile.").font(Theme.callout).foregroundStyle(Theme.ink)
                Button("Stop") { reader.stop() }.buttonStyle(SmallButtonStyle(primary: false))
            }
        } else {
            if let f = reader.finished {
                DeskCard(title: reader.problem == nil ? "ALL DONE" : "STOPPED PARTWAY") {
                    Text(OldMeetingReader.words(f)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if let p = reader.problem { Text(p).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                    Button("Got it") { withAnimation { reader.seen() } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            if !groups.isEmpty, !later {
            DeskCard(title: "LET JONAS READ THEM INTO YOUR PROJECTS?") {
                Text("Adds decisions, dates and history to each project. Uses your AI key, about two calls a meeting. Old actions stay out of Today.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                ForEach(groups, id: \.project) { g in
                    let on = !off.contains(g.project)
                    Divider().overlay(Theme.hairline)
                    Button { if on { off.insert(g.project) } else { off.remove(g.project) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.project).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(g.ids.count == 1 ? "1 meeting" : "\(g.ids.count) meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
                HStack(spacing: 10) {
                    if !ids.isEmpty { Button("Read these \(ids.count)") { reader.read(ids, store: store) }.buttonStyle(SmallButtonStyle(primary: true)) }
                    Button("Not now") { withAnimation { later = true } }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if let p = reader.problem { Text(p).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            }
            }
        }
    }
}
