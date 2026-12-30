import SwiftUI
import UniformTypeIdentifiers

// Give Jonas something (0.52, drawing 39, approved 2026-12-29): an email, a photo, a file or pasted words, read the way a meeting is.

/// What's being given, from any page.
@MainActor
final class Give: ObservableObject {
    static let shared = Give()
    @Published var draft: GiveDraft?
    @Published var adding: AddKind?
    @Published var problem: String?
    /// What was just given, on its way to being checked.
    @Published var checking: Checking?
    struct Checking: Identifiable, Equatable { let id: UUID }
    /// Another picker or sheet is still closing.
    private var project: String?

    func start(_ kind: AddKind?, about: AskAbout?) {
        if case .project(let p) = about?.scope { project = p } else { project = nil }
        if let kind { adding = kind } else { paste() }
    }

    private func paste() {
        if let picture = Platform.pasteboardPicture { _ = photo(picture); return }
        guard let s = Platform.pasteboardString, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { problem = "There's nothing to paste. Copy an email, some words or a picture first."; return }
        show(.words(s))
    }

    func photo(_ data: Data) -> Bool {
        guard let jpeg = PhotoStore.scaledJPEG(data) else { return false }
        var d = GiveDraft()
        d.photos = [jpeg]
        show(d)
        return true
    }

    func file(_ name: String, _ type: String, _ data: Data) -> Bool {
        guard let d = Self.draft(name, type, data) else { return false }
        if let p = d.problem { problem = p; return true }
        show(d.draft)
        return true
    }

    /// What the bytes are decides, not the name.
    nonisolated static func draft(_ name: String, _ type: String, _ data: Data) -> (draft: GiveDraft, problem: String?)? {
        var d = GiveDraft()
        if data.starts(with: Data("%PDF".utf8)) {
            if let p = MeetingSession.pdfProblem(data) { return (d, p) }
            if data.count > BriefPrompt.maxPDFBytes { return (d, "That PDF is over 10 MB, which is more than the AI can read. Save the pages that matter as a new PDF.") }
            d.files = [.init(name: name.isEmpty ? "Document.pdf" : name, kind: .pdf, data: data)]
            return (d, nil)
        }
        if name.lowercased().hasSuffix(".eml") || (UTType(type)?.conforms(to: .emailMessage) ?? false), let e = EmailText(eml: data) {
            guard !e.body.isEmpty else { return (d, "That email has no words in it. If it's a picture, give Jonas the picture.") }
            d.email = e
            d.text = String(e.body.prefix(GiveDraft.longest))
            return (d, nil)
        }
        if let o = OfficeText.read(data) {
            let s = o.words
            guard !s.isEmpty else { return (d, "That \(o.what) has no words in it. If it's a picture, give Jonas the picture.") }
            d.text = String(s.prefix(GiveDraft.longest))
            // Said, never silent: a long workbook is read as far as there's room.
            if s.count > GiveDraft.longest { d.cut = "It's long, so Jonas reads the first \(Int((Double(GiveDraft.longest) / Double(s.count) * 100).rounded()))% of it." }
            let base = (name as NSString).deletingPathExtension
            d.files = [.init(name: (base.isEmpty ? o.what : base) + ".txt", kind: .text, data: Data(d.text.utf8))]
            return (d, nil)
        }
        if let jpeg = PhotoStore.scaledJPEG(data) { d.photos = [jpeg]; return (d, nil) }
        guard let s = String(data: data, encoding: .utf8), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        d = .words(s)
        if d.email == nil { d.files = [.init(name: name.isEmpty ? "Note.txt" : name, kind: .text, data: data)] }
        return (d, nil)
    }

    private func show(_ d: GiveDraft) {
        var d = d
        d.project = project
        // The picker is on its way out; a sheet asked for now wouldn't open.
        let wait = adding != nil
        adding = nil
        Task { if wait { try? await Task.sleep(nanoseconds: 600_000_000) }; draft = d }
    }
}

/// The + in the bar: paste, take or choose.
struct GivePlus: View {
    let about: AskAbout?
    var body: some View {
        Menu {
            Section("Give Jonas something") {
                Button { Give.shared.start(nil, about: about) } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                if PhotoButton.hasCamera { Button { Give.shared.start(.camera, about: about) } label: { Label("Take a photo", systemImage: "camera") } }
                Button { Give.shared.start(.photo, about: about) } label: { Label("Choose a photo", systemImage: "photo") }
                Button { Give.shared.start(.file, about: about) } label: { Label("Choose a file", systemImage: "doc") }
            }
        } label: {
            Image(systemName: "plus").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.link)
                .frame(width: 32, height: 32).background(Circle().fill(Theme.track)).frame(width: 46).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Give Jonas something").accessibilityHint("An email, a photo or a file, read like a meeting")
        .help("Give Jonas an email, a photo or a file")
    }
}

/// On the app's first view: the pickers, the sheet, what he found, and (iPad and Mac) dropping something anywhere.
struct GiveHost: ViewModifier {
    let drops: Bool
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var give = Give.shared
    @State private var over = false

    /// Not plain text: the app's own cards are dragged as text.
    private static let types: [UTType] = [.emailMessage, .pdf, .image, .fileURL]

    func body(content: Content) -> some View {
        content
            .modifier(GiveDrop(on: drops, types: Self.types, over: $over, take: take))
            .overlay { if over { DropPanel() } }
            .adding($give.adding, photo: { give.photo($0) }, file: { give.file($0, $1, $2) }, email: true)
            .sheet(item: $give.draft) { d in GiveSheet(draft: d).environmentObject(store).sheetStyle() }
            #if os(iOS)
            .fullScreenCover(item: $give.checking) { c in SettleView(meetingID: c.id) { give.checking = nil }.environmentObject(store) }
            #else
            .sheet(item: $give.checking) { c in SettleView(meetingID: c.id) { give.checking = nil }.environmentObject(store).frame(minWidth: 860, minHeight: 640) }
            #endif
            .alert(give.problem ?? "", isPresented: Binding(get: { give.problem != nil }, set: { if !$0 { give.problem = nil } })) { Button("OK", role: .cancel) {} }
    }

    private func take(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first, let type = Self.types.first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { return false }
        let name = p.suggestedName ?? ""
        if type == .fileURL {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in if !AddButton.read(url, into: { give.file($0, $1, $2) }) { give.problem = Self.cant } }
            }
        } else {
            p.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                Task { @MainActor in
                    let named = type == .emailMessage && !name.lowercased().hasSuffix(".eml") ? name + ".eml" : name
                    if data.map({ give.file(named, type.identifier, $0) }) != true { give.problem = Self.cant }
                }
            }
        }
        return true
    }
    private static let cant = "That couldn't be read. Emails, PDFs, Word, Excel, pictures and plain text work; save PowerPoint as PDF."
}

private struct GiveDrop: ViewModifier {
    let on: Bool
    let types: [UTType]
    @Binding var over: Bool
    let take: ([NSItemProvider]) -> Bool
    func body(content: Content) -> some View { if on { content.onDrop(of: types, isTargeted: $over, perform: take) } else { content } }
}

private struct DropPanel: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "envelope").font(Theme.iconLarge).foregroundStyle(Theme.link)
            Text("Drop it here").font(Theme.Pic.item).foregroundStyle(Theme.ink)
            Text("Jonas reads it like a meeting").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground.opacity(0.94))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.link, style: StrokeStyle(lineWidth: 2.5, dash: [9, 7])).padding(18))
        .allowsHitTesting(false).accessibilityElement(children: .combine)
    }
}

/// What it is, its project, and anything he should know. Nothing is saved or sent before Read it.
struct GiveSheet: View {
    @State var draft: GiveDraft
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var looked = false
    @State private var likely: [Given.About] = []
    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle("Send to Jonas")
                    Text(draft.line).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                preview
                if let c = draft.cut { Text(c).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                goesWith
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Project").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        Text(draft.project ?? "Jonas works it out").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    if !store.products.isEmpty {
                        Menu("Change") {
                            ForEach(store.products) { p in Button(p.name) { draft.project = p.name } }
                            Divider()
                            Button("Jonas works it out") { draft.project = nil }
                        }
                        .font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).fixedSize().accessibilityLabel("Change the project")
                    }
                }
                .glassCard()
                TextField("Anything he should know? (optional)", text: $draft.note, axis: .vertical).textFieldStyle(.plain).lineLimit(1...4).font(Theme.Pic.plain)
                    .padding(14).frame(minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                Button(action: read) { Text("Read it").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                Text(Keychain.readAPIKey() == nil ? "It's kept, and read once your AI key is in Settings." : "It goes to the AI, as your meetings do.")
                    .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .screenBackground()
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !looked else { return }
            looked = true
            let open = store.openForGiving
            likely = GoesWith.best([draft.email?.subject, draft.text].compactMap { $0 }.joined(separator: " "), from: draft.email?.from, among: open.map { ($0.id, $0.title, $0.owner) }).compactMap { store.givenAbout($0) }
            if draft.about == nil { draft.about = likely.first }
            if draft.project == nil { draft.project = draft.about?.project.flatMap { store.project(named: $0)?.name } }
            if draft.project == nil { draft.project = draft.likely(store.products.map { (project: $0.name, also: $0.aliases) }) }
        }
    }

    /// The one item it's about, the project, or something else he picks.
    private var goesWith: some View {
        VStack(alignment: .leading, spacing: 0) {
            PicLabel("GOES WITH").padding(.bottom, 4)
            let shown = likely + (draft.about.map { a in likely.contains { $0.id == a.id } ? [] : [a] } ?? [])
            ForEach(shown, id: \.id) { a in pick(a.title, a.id == likely.first?.id ? "Best match" : a.project ?? "", on: draft.about?.id == a.id) { draft.about = a; if let p = a.project, let page = store.project(named: p) { draft.project = page.name } } }
            pick(draft.project.map { "Just \($0)" } ?? "Nothing in particular", draft.project == nil ? "Jonas works it out" : "The project, no single item", on: draft.about == nil) { draft.about = nil }
            Button("Something else") { choosing = true }.buttonStyle(.plain).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        .sheet(isPresented: $choosing) { ItemPicker { a in draft.about = a; if let p = a.project, let page = store.project(named: p) { draft.project = page.name }; choosing = false }.environmentObject(store).sheetStyle() }
    }

    private func pick(_ title: String, _ under: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.inkSecondary).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.named(title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var preview: some View {
        if let p = draft.photos.first, let image = PhotoThumb.image(p) {
            image.resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small)).frame(maxWidth: .infinity).accessibilityLabel("The photo")
        } else if !draft.text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if let s = draft.email?.subject, !s.isEmpty { Text(s).font(Theme.Pic.text).foregroundStyle(Theme.ink) }
                Text(draft.text).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(4)
            }
            .glassCard()
        }
    }

    private func read() {
        guard let id = GivenReader.shared.give(draft, store: store) else { Give.shared.problem = "That couldn't be kept. It may be too big (32 MB at most)."; dismiss(); return }
        dismiss()
        Task { try? await Task.sleep(nanoseconds: 500_000_000); Give.shared.checking = .init(id: id) }
    }
}

extension MeetingStore {
    /// Open actions and open lines on the pages he follows: what something can go with.
    var openForGiving: [(id: UUID, title: String, owner: String?, project: String?)] {
        let acts = keptMeetings.flatMap { m in (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe }.map { (id: $0.id, title: $0.text, owner: $0.owner, project: $0.projects(in: m).first) } }
        let lines = followedPages.flatMap { p in p.items.filter { !$0.closed && $0.outOfPlan != true && $0.kind != .decision }.map { (id: $0.id, title: $0.text, owner: $0.holder, project: Optional(p.name)) } }
        return acts + lines
    }
}

/// Picks one open item by its words, its person or its project.
struct ItemPicker: View {
    let pick: (Given.About) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    var body: some View {
        let words = typed.lowercased().split(separator: " ").map(String.init)
        let list = store.openForGiving.filter { i in let hay = [i.title, i.owner ?? "", i.project ?? ""].joined(separator: " ").lowercased(); return words.allSatisfy { hay.contains($0) } }
        NavigationStack {
            List(list.prefix(80), id: \.id) { i in
                Button { pick(.init(id: i.id, title: i.title, project: i.project)) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.named(i.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(store.named([i.owner, i.project].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $typed, prompt: "Words, a person or a project")
            .navigationTitle("Goes with").inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .frame(minWidth: 320, minHeight: 420)
    }
}

/// Everything that happened to one item, newest first, each leading to where it came from (0.62).
struct HappenedList: View {
    let id: UUID
    var open: ((UUID) -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @State private var all = false
    var body: some View {
        let list = store.whatHappened(id)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("WHAT HAPPENED").padding(.bottom, 4)
                ForEach(list.prefix(all ? 50 : 4)) { h in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    if let m = h.meeting, let open, store.meeting(m) != nil { Button { open(m) } label: { row(h, true) }.buttonStyle(.plain).accessibilityHint("Opens it") } else { row(h, false) }
                }
                if list.count > 4, !all { WordButton("All \(list.count)") { all = true } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func row(_ h: Happened, _ leads: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.named(h.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text(h.under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if leads { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
        }
        .padding(.vertical, 9).frame(minHeight: 48).contentShape(Rectangle())
    }
}

/// Its name, what it is, and the way back to the original.
struct GivenHead: View {
    let meeting: Meeting
    let given: Given
    let wide: Bool
    @State private var open = false

    var body: some View {
        HStack(spacing: 8) {
            Label(meeting.title, systemImage: given.kind.symbol).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            if !wide { Button("See the \(given.kind.word)") { open = true }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
        }
        .sheet(isPresented: $open) { NavigationStack { GivenOriginal(meeting: meeting, marks: []).screenBackground() }.sheetStyle() }
    }
}

/// The email, photo or file itself, with the lines he used marked.
struct GivenOriginal: View {
    let meeting: Meeting
    let marks: [String]

    var body: some View {
        let photos = MeetingTopics.photos(meeting), words = meeting.laps.first?.transcript ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PicLabel("THE \((meeting.given?.kind.word ?? "note").uppercased())")
                Text(([meeting.given?.from].compactMap { $0 } + [meeting.startedAt.formatted(.dateTime.month(.abbreviated).day())]).joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                ForEach(photos) { PhotoThumb(id: $0.id) }
                MeetingFilesSection(meeting: meeting)
                if !words.isEmpty {
                    if !photos.isEmpty || meeting.files != nil { PicLabel("WHAT HE READ") }
                    ReadingText(Self.marked(words, marks))
                    if !marks.isEmpty { Text("The marked lines are what he used.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
            }
            .glassCard().padding(18)
        }
    }

    /// The lines that hold the words behind each finding.
    static func marked(_ text: String, _ marks: [String]) -> AttributedString {
        var out = AttributedString(text)
        let lines = HeardContext.sentences(text).enumerated().map { HeardContext.Line(id: "\($0.offset)", at: .distantPast, speakers: [], text: $0.element, isHeard: false) }
        for i in Set(marks.compactMap { HeardContext.find($0, in: lines) }) {
            if let r = out.range(of: lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines)) { out[r].backgroundColor = Theme.selected }
        }
        return out
    }
}

/// Words in a photo or file he can't read, asked one at a time before he works anything out.
struct UnsureView: View {
    let meeting: Meeting
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var typed = ""
    @State private var typing = false

    var body: some View {
        let asks = meeting.given?.asks ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle(meeting.title)
                ForEach(MeetingTopics.photos(meeting)) { PhotoThumb(id: $0.id).frame(maxWidth: .infinity) }
                if let u = asks.first {
                    VStack(alignment: .leading, spacing: 10) {
                        PicLabel(asks.count == 1 ? "HE ISN\u{2019}T SURE" : "HE ISN\u{2019}T SURE OF \(asks.count) WORDS")
                        Text("What does this say?").font(Theme.Pic.say).foregroundStyle(Theme.ink)
                        Text("\u{201C}\(u.near.isEmpty ? "\u{2026}____\u{2026}" : u.near.replacingOccurrences(of: u.mark, with: "____"))\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                            .accessibilityLabel(u.near.replacingOccurrences(of: u.mark, with: "a word he can't read"))
                        FlowButtons {
                            ForEach(u.guesses, id: \.self) { g in Button(g) { answer(u, g) }.buttonStyle(SmallButtonStyle(primary: false)) }
                            Button("Type it") { typing = true }.buttonStyle(SmallButtonStyle(primary: false))
                            Button("I can\u{2019}t tell") { answer(u, nil) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                        if typing {
                            HStack {
                                TextField("The word", text: $typed).textFieldStyle(.plain).font(Theme.Pic.plain).frame(minHeight: 44).onSubmit { answer(u, typed) }
                                Button("Use it") { answer(u, typed) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                    }
                    .glassCard()
                }
                Button("Later", action: done).font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
    }

    private func answer(_ u: Given.Unsure, _ word: String?) {
        typed = ""; typing = false
        GivenReader.shared.answer(u, word, in: meeting.id, store: store)
    }
}
