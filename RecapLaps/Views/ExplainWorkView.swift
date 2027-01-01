import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

// Explain my work (0.32, approved 2026-12-28): one interview for the organization, the teams and the projects. The app asks what's missing one question at a
// time; the drawing changes as answers come in; and the same drawing is shared as a picture, a PDF, a PowerPoint slide or Mermaid text.

/// The talk, shared by the page and the questions over it (iPhone) or beside it (iPad and Mac).
@MainActor
final class ExplainTalk: ObservableObject {
    static let shared = ExplainTalk()

    struct Follow: Equatable { var words: String; var choices: [String] }

    /// iPhone: the questions are open over the page. iPad and Mac: they're put away.
    @Published var open = false
    @Published var away = false
    private(set) var listen = false

    @Published private(set) var work = MyWork(org: WorkMap(kind: .organization, title: ""))
    @Published private(set) var questions: [WorkQuestion] = []
    /// The last answer in the user's words, and what it changed.
    @Published private(set) var said: String?
    @Published private(set) var landed: [WorkFact] = []
    /// A question of the AI's own, when a name could be two people.
    @Published private(set) var follow: Follow?
    @Published private(set) var note: String?
    @Published private(set) var working = false
    @Published var problem: String?
    /// Someone put on a project before anyone said which team they're on.
    private var waiting: [WorkFact] = []
    private var before: [String] = []
    private var answered = 0
    private var undone: UUID?

    /// For the pictures.
    func pretend(_ said: String, _ facts: [WorkFact], _ store: MeetingStore) { refresh(store); land(facts, store); self.said = said; landed = facts; UndoCenter.shared.startFresh(); undone = nil }

    func start(listen: Bool = false) { self.listen = listen; away = false; open = true }
    func tookListening() -> Bool { defer { listen = false }; return listen }

    /// Everyone and everything as it is now.
    func refresh(_ store: MeetingStore) {
        let w = store.myWork()
        if w != work { work = w }
        let q = w.questions
        if q != questions { questions = q }
        // An answer taken back isn't said to be true any more.
        if let u = undone, !UndoCenter.shared.recent.contains(where: { $0.id == u }) { landed = []; said = nil; undone = nil }
    }

    /// The one question on screen.
    var question: WorkQuestion? {
        if let p = waiting.first?.person, work.team(of: p).isEmpty {
            return WorkQuestion(id: "team:" + KnowHow.plain(p), about: .teams, words: "Which team is \(work.first(p)) on?",
                                choices: work.teams.prefix(3).map { .init(words: $0.name, facts: [.team(p, $0.name, leads: false)]) } + [.init(words: "None of them", facts: [])], hint: work.seen[KnowHow.plain(p)]?.first ?? "")
        }
        return questions.first
    }

    /// People and projects the last answer changed, drawn in pink.
    var changed: Set<String> {
        var out = Set<String>()
        for f in landed {
            if let p = f.person { out.insert(KnowHow.plain(p)) }
            if case .leads(let j, _) = f { out.insert("project:" + ProjectStatus.key(j)) }
        }
        return out
    }

    func choose(_ c: WorkQuestion.Choice, _ q: WorkQuestion, _ store: MeetingStore) {
        problem = nil
        note = nil
        said = c.words
        if c.facts.isEmpty {
            landed = []
            waiting.removeAll { $0.person.map { "team:" + KnowHow.plain($0) } == q.id }
            store.workAside = store.workAside.union([q.id])
        } else { land(c.facts, store) }
        refresh(store)
    }

    func land(_ facts: [WorkFact], _ store: MeetingStore) {
        var done = store.apply(facts, to: work)
        let ready = waiting.filter { f in f.person.map { !store.knowHow.area(of: $0).isEmpty } ?? false }
        if !ready.isEmpty {
            waiting.removeAll { ready.contains($0) }
            done += store.apply(ready, to: work)
        }
        landed = done
        if !done.isEmpty { answered += 1; undone = UndoCenter.shared.recent.first?.id; TubeDrums.play(.done) }
        refresh(store)
        if let w = done.first { Platform.announce(done.count == 1 ? w.words(work.first) : "\(done.count) things noted") }
    }

    /// Words spoken or typed: read by the AI, changed here.
    func send(_ raw: String, _ store: MeetingStore) async {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !working else { return }
        if follow == nil, let q = question, let c = q.plainAnswer(t, people: store.everyone) { choose(c, q, store); return }
        guard let client = ClaudeClient.current(deep: false) else { problem = ClaudeError.noKey.userMessage; return }
        let asked = follow?.words ?? question?.words ?? ""
        problem = nil
        note = nil
        working = true
        said = t
        landed = []
        defer { working = false }
        do {
            guard let r = ExplainPrompt.parse(try await client.send(ExplainPrompt.request(work, asked: asked, said: t, before: before, about: follow == nil ? question.flatMap { work.seen[$0.id.components(separatedBy: ":").last ?? ""] } ?? [] : []))) else { problem = "The reply couldn\u{2019}t be read. Say it again."; return }
            before = Array((before + [asked.isEmpty ? t : "\(asked) \(t)"]).suffix(6))
            refresh(store)
            let f = store.workFacts(r, work)
            waiting += f.later
            follow = r.ask.isEmpty ? nil : Follow(words: r.ask, choices: r.choices)
            if !f.facts.isEmpty { land(f.facts, store) }
            note = !r.say.isEmpty ? r.say : f.facts.isEmpty && f.later.isEmpty && r.ask.isEmpty ? "I couldn\u{2019}t use that. Say it another way, or tap an answer." : nil
        } catch { problem = ClaudeClient.message(for: error) }
    }

    /// Put down. Once something was answered, or nothing's left, Today stops offering it.
    func finish() {
        if answered > 0 || questions.isEmpty { UserDefaults.standard.set(true, forKey: MeetingStore.workDoneKey) }
        said = nil
        landed = []
        follow = nil
        note = nil
        problem = nil
        open = false
        away = true
    }
}

// MARK: The first page on iPhone; the drawing with the questions beside it on iPad and Mac

struct ExplainWorkPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var talk = ExplainTalk.shared
    @State private var part = "Organization"

    var body: some View {
        Group {
            if wide {
                HStack(spacing: 0) {
                    MyWorkView(wide: true, part: $part, push: push)
                    if !talk.away {
                        Rectangle().fill(Theme.hairline).frame(width: 1)
                        ExplainQuestions(beside: true).frame(width: 356).background(Theme.surface.ignoresSafeArea())
                    }
                }
            } else { first }
        }
        .screenBackground()
        .deskPageTitle(wide ? "My work" : "Explain my work")
        .modifier(KeepsWork())
        #if os(iOS)
        .fullScreenCover(isPresented: Binding(get: { !wide && talk.open }, set: { if !$0 { talk.finish() } })) { ExplainQuestions().environmentObject(store).background(Theme.ground.ignoresSafeArea()) }
        #endif
        .onAppear {
            if wide { talk.away = false }
            if Demo.isOn { if let p = Demo.workPart { part = p }; if Demo.screen == "p-explain-ask", !wide { talk.open = true } }
        }
    }

    private var first: some View {
        let left = talk.questions
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle("Explain my work")
                Text("Talk me through it, and I\u{2019}ll draw it. Stop any time.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                VStack(spacing: 10) {
                    row("Organization", .organization, left, first: true)
                    row("Teams", .teams, left)
                    row("Projects", .projects, left)
                }
                .glassCard()
                Button { talk.start() } label: { Text(left.isEmpty ? "Tell me what changed" : left.count == 1 ? "Go on, 1 question left" : "Go on, \(left.count) questions left").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                HowWorkRunsRow(push: push)
                Button("Start over") { store.startWorkOver() }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityHint("Asks everything again and clears who works for whom. People, teams and projects stay.")
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
        }
    }

    private func row(_ title: String, _ about: WorkQuestion.About, _ left: [WorkQuestion], first: Bool = false) -> some View {
        let p = talk.work.progress(about, left)
        return Button { push(.myWork(title)) } label: {
            VStack(spacing: 0) {
                if !first { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 9) }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(p.words).font(p.warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(p.warn ? Theme.warning : Theme.inkSecondary)
                        ProgressView(value: p.part).tint(Theme.line).padding(.top, 8).accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                }
                .frame(minHeight: 58)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Keeps the picture true to what's stored while a page shows it.
struct KeepsWork: ViewModifier {
    @EnvironmentObject private var store: MeetingStore
    private var stamp: String {
        [store.mapBook.updatedAt.timeIntervalSince1970, store.knowHow.updatedAt.timeIntervalSince1970, store.projects.map(\.updatedAt.timeIntervalSince1970).max() ?? 0].map { "\($0)" }.joined(separator: "|")
            + "|\(store.projects.count)|\(store.people.hashValue)|\(store.workAside.count)|\(store.jira.items.count)"
    }
    func body(content: Content) -> some View {
        content.onAppear { store.keepOrgMap() }.onChange(of: stamp, initial: true) { _, _ in ExplainTalk.shared.refresh(store) }
    }
}

struct HowWorkRunsRow: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        let maps = store.mapBook.maps.filter { $0.kind == .process }.sorted { $0.updatedAt > $1.updatedAt }
        Button { push(.maps) } label: {
            PicRow(title: "How work runs", detail: maps.isEmpty ? "Draw something your team does again and again" : maps.count == 1 ? maps[0].title : "\(maps[0].title), and \(maps.count - 1) more") { EmptyView() } end: {
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .glassCard().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Button { push(.follows) } label: {
            PicRow(title: "What I follow", detail: "Your people, and how much of each project") { EmptyView() } end: {
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .glassCard().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: One question at a time

struct ExplainQuestions: View {
    var beside = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var talk = ExplainTalk.shared
    @StateObject private var voice = VoiceTalk()
    @State private var text = ""
    @State private var opened: PersonSheetID?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                let n = talk.questions.count
                Text(n == 0 ? "Nothing left to ask" : n == 1 ? "1 question left" : n > 9 ? "\(n) left, most useful first" : "\(n) questions left").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: 8)
                Button("Done for now") { voice.cancel(); typing = false; talk.finish() }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44)
            }
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        heard
                        Spacer(minLength: 18)
                        asking
                    }
                    .frame(minHeight: geo.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                #if os(iOS)
                .scrollDismissesKeyboard(.interactively)
                #endif
            }
            if !beside { InlineUndo() }
            if voice.phase != .idle || voice.problem != nil { VoiceStatus(voice: voice) }
            bar
        }
        .padding(.horizontal, beside ? 20 : 18).padding(.top, beside ? 16 : 8).padding(.bottom, beside ? 20 : 10)
        .sheet(item: $opened) { p in WorkPersonSheet(name: p.name).environmentObject(store).presentationDetents([.height(480), .large]).sheetStyle() }
        .modifier(KeepsWork())
        .onAppear { if talk.tookListening() { Task { await voice.begin(terms: terms); voice.latch() } } }
        .onDisappear { voice.cancel() }
    }

    private var terms: [String] { store.people.map(\.name) + store.knowHow.areas.map(\.name) + store.products.map(\.name) }

    /// What they said, and what it changed.
    @ViewBuilder private var heard: some View {
        if let s = talk.said {
            Text(s).font(Theme.Pic.plain).foregroundStyle(Theme.onButton).padding(.horizontal, 16).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.button))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
                .accessibilityLabel("You said: \(s)")
        }
        if !talk.landed.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(talk.landed, id: \.self) { f in
                    Button { change(f) } label: {
                        HStack(spacing: 9) {
                            Pic(.check, 18, weight: 2.5, color: Theme.link)
                            Text(f.words(talk.work.first)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).contentShape(Rectangle().inset(by: -4))
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens it to change it")
                }
                Text("Tap one to change it").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .glassCard()
        }
        if let n = talk.note { Text(n).font(Theme.Pic.sub).foregroundStyle(Theme.ink) }
        if let p = talk.problem {
            Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning)
            if let s = talk.said, !talk.working { Button("Try again") { Task { await talk.send(s, store) } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
        }
    }

    @ViewBuilder private var asking: some View {
        if talk.working { ProgressView().tint(Theme.accentText).accessibilityLabel("Reading that") } else if let f = talk.follow {
            ask(f.words)
            ForEach(f.choices, id: \.self) { c in choice(c) { Task { await talk.send(c, store) } } }
        } else if let q = talk.question {
            ask(q.words)
            if !q.hint.isEmpty { Text(q.hint).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
            if q.id == "teams" { Text("Say them all at once, and who leads each if you know.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            ForEach(q.choices) { c in choice(c.words) { talk.choose(c, q, store) } }
        } else {
            ask("That\u{2019}s all I need")
            Text("Tell me when something changes, and I\u{2019}ll change the drawing.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func ask(_ words: String) -> some View {
        Text(words).font(beside ? Theme.Pic.ask : Theme.Pic.big).tracking(-0.3).tight(1.12).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }

    private func choice(_ words: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(words).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bar: some View {
        HStack(spacing: 8) {
            TextField("Say it or type it", text: $text, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.plain).foregroundStyle(Theme.ink).lineLimit(1...4).focused($typing)
                .submitLabel(.send).returnSends($text, send)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                TalkButton(voice: voice, terms: { terms }, send: { s in Task { await talk.send(s, store) } })
            } else {
                Button(action: send) { Pic(.send, 22, color: Theme.onButton).frame(width: 44, height: 44).background(Circle().fill(Theme.button)) }.buttonStyle(.plain).disabled(talk.working).accessibilityLabel("Send")
            }
        }
        .padding(.leading, 18).padding(.trailing, 5).frame(minHeight: 56)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
    }

    private func send() {
        let t = text
        text = ""
        typing = false
        Task { await talk.send(t, store) }
    }

    /// Anything about a person opens them; what waits on what turns over.
    private func change(_ f: WorkFact) {
        if case .waits(let j, let from, let to, let yes, let w) = f { talk.land([.waits(project: j, from: from, to: to, yes: !yes, words: w)], store) }
        else if let p = f.person { opened = PersonSheetID(name: p) }
    }
}

struct PersonSheetID: Identifiable, Equatable { let name: String; var id: String { name } }

// MARK: My work

/// The three drawings. On iPhone the teams and projects are cards, because a wide drawing can't be read there.
struct MyWorkView: View {
    var wide = false
    @Binding var part: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var talk = ExplainTalk.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sharing = false
    @State private var adding = false
    @State private var typed = ""
    @State private var opened: PersonSheetID?
    @State private var leading: PersonSheetID?

    static let parts = ["Organization", "Teams", "Projects"]
    private var drawn: Bool { !typeSize.isAccessibilitySize && (wide || part == "Organization") }

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            HStack(alignment: .top, spacing: 8) {
                BigTitle("My work", wide: wide)
                if wide, talk.away { Button(talk.questions.isEmpty ? "Change it" : "\(talk.questions.count) left") { talk.start() }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize().accessibilityLabel("Go on with the questions") }
                Button("Share") { sharing = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().disabled(empty)
                Menu {
                    Button("Add someone", systemImage: "plus") { typed = ""; adding = true }
                    if (store.orgMap?.toConfirm ?? 0) > 0 { Button("Everything dashed is right", systemImage: "checkmark") { store.confirmWork() } }
                    Button("Start over", systemImage: "arrow.counterclockwise") { store.startWorkOver() }
                } label: {
                    Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 44, height: 41)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("More")
            }
            PicSegments(choices: Self.parts, picked: $part, wide: wide)
            if drawn {
                canvas
                Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if wide { HowWorkRunsRow(push: push) }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch part {
                        case "Teams": teams
                        case "Projects": projects
                        default: if let m = store.orgMap { MapSteps(map: m) { opened = PersonSheetID(name: $0.title) } }
                        }
                        if wide { HowWorkRunsRow(push: push) }
                    }
                    .padding(.bottom, 14)
                }
            }
        }
        .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $opened) { p in WorkPersonSheet(name: p.name).environmentObject(store).presentationDetents([.height(480), .large]).sheetStyle() }
        .sheet(isPresented: $sharing) { ShareWorkSheet(part: part).environmentObject(store).presentationDetents([.height(500), .large]).sheetStyle() }
        .confirmationDialog(leading.map { "Who leads \($0.name)?" } ?? "", isPresented: Binding(get: { leading != nil }, set: { if !$0 { leading = nil } }), titleVisibility: .visible, presenting: leading) { p in
            ForEach(leaders(p.name), id: \.self) { n in Button(n) { talk.land([.leads(project: p.name, n)], store) } }
            Button("Nobody yet") { talk.land([.leads(project: p.name, "")], store) }
        }
        .alert("Add someone", isPresented: $adding) {
            TextField("Name", text: $typed)
            Button("Add") {
                let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                store.apply([.worksFor(t, nil)], to: talk.work)
                talk.refresh(store)
                opened = PersonSheetID(name: t)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var empty: Bool { talk.work.org.boxes.isEmpty && talk.work.teams.isEmpty && talk.work.projects.isEmpty }

    private func leaders(_ project: String) -> [String] {
        let on = talk.work.projects.first { $0.name == project }?.people ?? []
        return on + talk.work.teams.compactMap(\.lead).filter { l in !on.contains { KnowHow.plain($0) == KnowHow.plain(l) } }
    }

    private var drawing: WorkDrawing {
        switch part {
        case "Teams": return .teams(talk.work)
        case "Projects": return .projects(talk.work)
        default: return .organization(talk.work)
        }
    }

    private var under: String {
        let open = drawing.boxes.contains { $0.style == .open }
        let key = [talk.landed.isEmpty ? nil : "Pink: just changed.", open ? "Dashed: not confirmed yet." : nil].compactMap { $0 }.joined(separator: " ")
        switch part {
        case "Projects": return [WorkDrawing.arrowWords(talk.work), key].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        case "Teams": return key.isEmpty ? "Tap someone to change them." : key
        default: return [key, wide ? "Tap someone to change them, or drag them onto who they work for." : "Tap someone to change them."].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    private var canvas: some View {
        let d = drawing
        return Group {
            if d.isEmpty {
                Text(part == "Projects" ? "No projects yet." : part == "Teams" ? "No teams yet. Tell me which ones you work with." : "Nobody on it yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WorkCanvas(drawing: d, changed: talk.changed, open: { b in
                    if let p = b.person { opened = PersonSheetID(name: p) } else if let j = b.project { leading = PersonSheetID(name: j) }
                }, lead: { leading = PersonSheetID(name: $0) }, move: part == "Organization" ? { who, boss in
                    guard let a = d.box(who)?.person, let b = d.box(boss)?.person, a != b else { return }
                    talk.land([.worksFor(a, b)], store)
                } : nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    // MARK: Cards

    @ViewBuilder private var teams: some View {
        let w = talk.work
        ForEach(w.teams) { t in
            let maybe = w.toPlace.filter { w.likelyTeam($0) == t.name }
            VStack(alignment: .leading, spacing: 10) {
                PicLabel(t.name.uppercased())
                if t.everyone.isEmpty, maybe.isEmpty { Text("Nobody listed").font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
                ForEach(Array((t.everyone + maybe).enumerated()), id: \.offset) { i, n in
                    let on = w.projects(of: n).joined(separator: ", "), leads = t.lead.map(KnowHow.plain) == KnowHow.plain(n), open = maybe.contains(n)
                    Button { opened = PersonSheetID(name: n) } label: {
                        PicRow(title: GoesBy.shown(n), detail: open ? "On \(t.name)?" : [leads ? "Leads" : nil, on.isEmpty ? nil : on].compactMap { $0 }.joined(separator: ". "), warn: open, first: i == 0) { EmptyView() } end: { PicFace(name: n) }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .glassCard(highlight: t.everyone.contains { talk.changed.contains(KnowHow.plain($0)) } ? Theme.pink : nil)
        }
        if w.teams.isEmpty { Text("No teams yet. Tell me which ones you work with.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
    }

    @ViewBuilder private var projects: some View {
        let w = talk.work
        ForEach(w.projects) { p in
            let lead = p.lead ?? ""
            VStack(alignment: .leading, spacing: 10) {
                Button { leading = PersonSheetID(name: p.name) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(Theme.Pic.question).foregroundStyle(Theme.ink)
                            Text(lead.isEmpty ? "Nobody leads it" : "\(w.first(lead)) leads").font(lead.isEmpty ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(lead.isEmpty ? Theme.warning : Theme.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        PicFace(name: lead.isEmpty ? nil : lead)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Changes who leads it")
                ForEach(Array(p.cells.enumerated()), id: \.offset) { _, c in
                    Button { if let n = c.who { opened = PersonSheetID(name: n) } } label: {
                        PicRow(title: c.title, detail: [c.team, c.who.map(w.first) ?? "nobody"].joined(separator: ", "), warn: c.who == nil, first: false) { EmptyView() } end: { EmptyView() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(c.who == nil)
                }
                ForEach(Array(p.waits.filter(\.sure).enumerated()), id: \.offset) { _, h in Text("\(h.toTitle) waits on \(h.fromTitle).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .glassCard(highlight: talk.changed.contains("project:" + ProjectStatus.key(p.name)) ? Theme.pink : nil)
        }
        if w.projects.isEmpty { Text("No projects yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
    }
}

/// iPhone: one of the three, opened from the first page.
struct MyWorkPage: View {
    @State var part: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var talk = ExplainTalk.shared
    var body: some View {
        MyWorkView(part: $part, push: push).screenBackground().deskPageTitle("My work").modifier(KeepsWork())
            #if os(iOS)
            .fullScreenCover(isPresented: Binding(get: { talk.open }, set: { if !$0 { talk.finish() } })) { ExplainQuestions().environmentObject(store).background(Theme.ground.ignoresSafeArea()) }
            #endif
    }
}

// MARK: The drawing on screen

/// The drawing, shrunk to fit as far as it stays readable, then scrolled.
struct WorkCanvas: View {
    let drawing: WorkDrawing
    var changed: Set<String> = []
    let open: (WorkDrawing.Box) -> Void
    let lead: (String) -> Void
    var move: ((String, String) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            // Three teams side by side fit an iPhone; a wider organization scrolls.
            let fit = min((geo.size.width - 20) / max(1, drawing.size.width), (geo.size.height - 20) / max(1, drawing.size.height))
            let k = min(1.15, max(0.6, fit))
            ScrollView([.horizontal, .vertical]) {
                WorkSheet(drawing: drawing, changed: changed, open: open, lead: lead, move: move)
                    .scaleEffect(k, anchor: .topLeading)
                    .frame(width: drawing.size.width * k, height: drawing.size.height * k, alignment: .topLeading)
                    .padding(10)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
        }
    }
}

/// The drawing itself, at full size: also what's shared. With no `open`, nothing can be tapped.
struct WorkSheet: View {
    let drawing: WorkDrawing
    var changed: Set<String> = []
    var open: ((WorkDrawing.Box) -> Void)? = nil
    var lead: ((String) -> Void)? = nil
    var move: ((String, String) -> Void)? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(drawing.rules, id: \.self) { y in Rectangle().fill(Theme.hairline).frame(width: drawing.size.width, height: 1).offset(y: y) }
            ForEach(drawing.lines) { line($0) }
            ForEach(drawing.words) { w in words(w).frame(width: w.rect.width, height: w.rect.height, alignment: .leading).offset(x: w.rect.minX, y: w.rect.minY) }
            ForEach(drawing.boxes) { b in box(b).frame(width: b.rect.width, height: b.rect.height).offset(x: b.rect.minX, y: b.rect.minY) }
        }
        .frame(width: drawing.size.width, height: drawing.size.height, alignment: .topLeading)
    }

    @ViewBuilder private func words(_ w: WorkDrawing.Words) -> some View {
        let t = Text(w.text).lineLimit(1).minimumScaleFactor(0.7)
        switch w.kind {
        case .label: t.font(Theme.Pic.boxLabel).foregroundStyle(Theme.inkSecondary)
        case .name:
            if let lead, let p = w.project {
                Button { lead(p) } label: { t.font(Theme.Pic.boxProject).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle().inset(by: -12)) }.buttonStyle(.plain).accessibilityHint("Changes who leads it")
            } else { t.font(Theme.Pic.boxProject).foregroundStyle(Theme.ink) }
        case .small: t.font(Theme.Pic.boxWords).foregroundStyle(w.project.map { changed.contains("project:" + ProjectStatus.key($0)) } == true ? Theme.link : Theme.inkSecondary)
        case .warn: t.font(Theme.Pic.boxLabel).foregroundStyle(Theme.warning)
        }
    }

    @ViewBuilder private func box(_ b: WorkDrawing.Box) -> some View {
        let new = b.person.map { changed.contains(KnowHow.plain($0)) } ?? false
        let face = WorkBoxFace(box: b, new: new)
        if let open {
            let button = Button { open(b) } label: { face }.buttonStyle(.plain)
                .accessibilityLabel([b.project, b.title, b.sub, b.style == .open ? "not confirmed" : nil].compactMap { $0 }.joined(separator: ", ")).accessibilityHint("Opens it to change it")
            if let move {
                button.draggable(b.id).dropDestination(for: String.self) { ids, _ in
                    guard let who = ids.first, drawing.box(who) != nil, who != b.id else { return false }
                    move(who, b.id)
                    return true
                }
            } else { button }
        } else { face }
    }

    private func line(_ l: WorkDrawing.Line) -> some View {
        let color = l.arrow ? Theme.accentText : l.sure ? Theme.inkFaint : Theme.warning
        return ZStack(alignment: .topLeading) {
            Path { p in
                guard let f = l.points.first else { return }
                p.move(to: f)
                for q in l.points.dropFirst() { p.addLine(to: q) }
            }
            .stroke(color, style: StrokeStyle(lineWidth: l.arrow ? 3 : 2, lineJoin: .round, dash: l.sure ? [] : [5, 5]))
            if l.arrow, let e = l.points.last, l.points.count > 1 {
                let f = l.points[l.points.count - 2], a = atan2(e.y - f.y, e.x - f.x)
                Path { p in
                    p.move(to: CGPoint(x: e.x - 9 * cos(a - 0.7), y: e.y - 9 * sin(a - 0.7)))
                    p.addLine(to: e)
                    p.addLine(to: CGPoint(x: e.x - 9 * cos(a + 0.7), y: e.y - 9 * sin(a + 0.7)))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// One box. Pink: just changed. Dashed: not confirmed.
struct WorkBoxFace: View {
    let box: WorkDrawing.Box
    var new = false
    var body: some View {
        let top = box.style == .top, open = box.style == .open
        VStack(spacing: 1) {
            Text(box.title).font(Theme.Pic.boxName).foregroundStyle(top ? Theme.onButton : Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            if !box.sub.isEmpty { Text(box.sub).font(Theme.Pic.boxWords).foregroundStyle(top ? Theme.onButton : open ? Theme.warning : Theme.inkSecondary).lineLimit(1).minimumScaleFactor(0.75) }
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(top ? Theme.button : Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
            .strokeBorder(new ? Theme.pink : open ? Theme.warning : top ? Theme.button : Theme.outline, style: StrokeStyle(lineWidth: new ? 3 : open ? 2 : 1.5, dash: open && !new ? [5, 5] : [])))
        .contentShape(Rectangle())
    }
}

// MARK: One person, by hand

struct WorkPersonSheet: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var talk = ExplainTalk.shared
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var naming = false
    @State private var notice: String?

    var body: some View {
        let w = talk.work, teams = w.team(of: name), likely = w.likelyTeam(name), boss = w.boss(of: name), on = w.projects(of: name)
        let job = store.people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    BigTitle(name)
                    Button("Take off") { talk.land([.left(name)], store); dismiss() }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44)
                        .accessibilityHint("Takes them out of the drawing, their teams and their projects. They stay on your people list.")
                }
                VStack(spacing: 10) {
                    Button { typed = job; naming = true } label: { row("Job", job.isEmpty ? "Not said" : job, first: true) }.buttonStyle(.plain)
                    Menu {
                        ForEach(store.knowHow.areas) { a in
                            let isOn = teams.contains { $0.id == a.id }
                            Button { team(a.name, !isOn, teams.map(\.name)) } label: { if isOn { Label(a.name, systemImage: "checkmark") } else { Text(a.name) } }
                        }
                    } label: { row("Team", !teams.isEmpty ? NextStep.list(teams.map(\.name)) : likely.map { "\($0), not confirmed" } ?? "Not on one yet", warn: teams.isEmpty) }.buttonStyle(.plain)
                    Menu {
                        ForEach(w.org.boxes.filter { KnowHow.plain($0.title) != KnowHow.plain(name) }) { b in
                            Button { talk.land([.worksFor(name, b.title)], store) } label: { if boss.map({ KnowHow.plain($0.name) }) == KnowHow.plain(b.title) { Label(b.title, systemImage: "checkmark") } else { Text(b.title) } }
                        }
                        Button("Nobody here") { talk.land([.worksFor(name, nil)], store) }
                    } label: { row("Works for", boss.map { $0.sure ? $0.name : "\($0.name), not confirmed" } ?? "Nobody here", warn: boss?.sure == false) }.buttonStyle(.plain)
                    Menu {
                        ForEach(w.projects) { p in
                            let isOn = on.contains(p.name)
                            Button { put(p.name, !isOn) } label: { if isOn { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } }
                        }
                        Section("Leads") {
                            ForEach(w.projects) { p in
                                let isOn = p.lead.map(KnowHow.plain) == KnowHow.plain(name)
                                Button { lead(p.name, !isOn) } label: { if isOn { Label("Leads \(p.name)", systemImage: "checkmark") } else { Text("Leads \(p.name)") } }
                            }
                        }
                    } label: { row("Projects", on.isEmpty ? "None yet" : on.map { w.leads(of: name).contains($0) ? "\($0) (leads)" : $0 }.joined(separator: ", ")) }.buttonStyle(.plain)
                }
                .glassCard()
                if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
                Button {
                    var f: [WorkFact] = []
                    if teams.isEmpty, let likely { f.append(.team(name, likely, leads: false)) }
                    if let b = boss, !b.sure { f.append(.worksFor(name, b.name)) }
                    if !f.isEmpty { talk.land(f, store) }
                    dismiss()
                } label: { Text("That\u{2019}s right").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 14)
        }
        .alert("\(w.first(name))\u{2019}s job", isPresented: $naming) {
            TextField("Database lead", text: $typed)
            Button("Save") { talk.land([.job(name, typed.trimmingCharacters(in: .whitespacesAndNewlines))], store) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func team(_ t: String, _ on: Bool, _ had: [String]) {
        if on { talk.land([.team(name, t, leads: false)], store) } else { store.setTeams(had.filter { $0 != t }, for: name); talk.refresh(store) }
    }

    private func lead(_ project: String, _ on: Bool) {
        if on { talk.land([.leads(project: project, name)], store) } else {
            store.editProject(project, label: "\(talk.work.first(name)) doesn\u{2019}t lead \(project)") { $0.lead = nil }
            talk.refresh(store)
        }
    }

    private func put(_ project: String, _ on: Bool) {
        notice = nil
        if on {
            guard !store.knowHow.area(of: name).isEmpty else { notice = "Choose a team first, so the drawing knows where to put them."; return }
            talk.land([.on(name, project)], store)
        } else {
            let mine = store.knowHow.covers.filter { c in KnowHow.plain(c.person) == KnowHow.plain(name) && c.project.map { store.project(named: project)?.matches($0) == true } == true }
            if mine.isEmpty { notice = "They have open work on \(project), so they stay on it until that\u{2019}s done or someone else has it." }
            UndoCenter.shared.together("\(talk.work.first(name)) isn\u{2019}t on \(project)") { for c in mine { store.removeCover(c) } }
            talk.refresh(store)
        }
    }

    private func row(_ title: String, _ detail: String, warn: Bool = false, first: Bool = false) -> some View {
        PicRow(title: title, detail: detail, warn: warn, first: first) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }.contentShape(Rectangle())
    }
}

// MARK: Sharing

struct ShareWorkSheet: View {
    @State var part: String
    @ObservedObject private var talk = ExplainTalk.shared
    @State private var copied = false

    private var drawings: [WorkDrawing] {
        let all: [WorkDrawing] = [.organization(talk.work), .teams(talk.work), .projects(talk.work)]
        return (part == "All" ? all : all.filter { $0.title == part }).filter { !$0.isEmpty }
    }

    var body: some View {
        let d = drawings, name = part == "All" ? "My work" : part
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle("Share it")
                VStack(spacing: 10) {
                    ShareLink(item: WorkPicture(drawings: d, name: name), preview: SharePreview(name)) { row("Picture", "For Teams or an email", first: true) }.buttonStyle(.plain)
                    ShareLink(item: WorkPDF(drawings: d, name: name), preview: SharePreview(name)) { row("PDF", "To print or attach") }.buttonStyle(.plain)
                    ShareLink(item: WorkSlide(drawings: d, name: name), preview: SharePreview(name)) { row(d.count == 1 ? "PowerPoint slide" : "PowerPoint slides", "Boxes you can move") }.buttonStyle(.plain)
                    Button {
                        Platform.pasteboardString = d.map(\.mermaid).joined(separator: "\n")
                        copied = true
                        Platform.announce("Copied")
                    } label: { row("Text for other tools", copied ? "Copied. Paste it where you need it." : "Mermaid, for Confluence or an AI") }.buttonStyle(.plain)
                }
                .glassCard()
                .disabled(d.isEmpty)
                PicSegments(choices: MyWorkView.parts + ["All"], picked: $part)
                Text("People\u{2019}s full names are in it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 14)
        }
        .onChange(of: part) { _, _ in copied = false }
    }

    private func row(_ title: String, _ detail: String, first: Bool = false) -> some View {
        PicRow(title: title, detail: detail, first: first) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }.contentShape(Rectangle())
    }
}

struct WorkPicture: Transferable {
    let drawings: [WorkDrawing]
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { p in try await WorkExport.png(p.drawings) }.suggestedFileName { $0.name + ".png" }
    }
}

struct WorkPDF: Transferable {
    let drawings: [WorkDrawing]
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { p in try await WorkExport.pdf(p.drawings) }.suggestedFileName { $0.name + ".pdf" }
    }
}

struct WorkSlide: Transferable {
    let drawings: [WorkDrawing]
    let name: String
    static let type = UTType("org.openxmlformats.presentationml.presentation") ?? .presentation
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: type) { p in
            guard let d = SlideFile.data(p.drawings, footer: "As of \(Date().formatted(.dateTime.month(.wide).day().year()))") else { throw WorkExport.Failed() }
            return d
        }
        .suggestedFileName { $0.name + ".pptx" }
    }
}

@MainActor
enum WorkExport {
    struct Failed: Error {}

    private static func page(_ d: WorkDrawing) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(d.title).font(Theme.title()).foregroundStyle(Theme.ink)
            WorkSheet(drawing: d)
            if d.boxes.contains(where: { $0.style == .open }) { Text("Dashed: not confirmed yet.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        .padding(28).background(Theme.surface)
    }

    private static func plain<V: View>(_ v: V) -> some View { v.environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large) }

    static func png(_ list: [WorkDrawing]) throws -> Data {
        guard !list.isEmpty else { throw Failed() }
        let r = ImageRenderer(content: plain(VStack(alignment: .leading, spacing: 0) { ForEach(list, id: \.title) { page($0) } }.background(Theme.surface)))
        r.scale = 2
        #if os(iOS)
        guard let d = r.uiImage?.pngData() else { throw Failed() }
        return d
        #else
        guard let t = r.nsImage?.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { throw Failed() }
        return d
        #endif
    }

    /// One page each.
    static func pdf(_ list: [WorkDrawing]) throws -> Data {
        guard !list.isEmpty else { throw Failed() }
        let out = NSMutableData()
        guard let to = CGDataConsumer(data: out), let pdf = CGContext(consumer: to, mediaBox: nil, nil) else { throw Failed() }
        for d in list {
            ImageRenderer(content: plain(page(d))).render { size, draw in
                var box = CGRect(origin: .zero, size: size)
                let media = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
                pdf.beginPDFPage([kCGPDFContextMediaBox as String: media] as CFDictionary)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return out as Data
    }
}
