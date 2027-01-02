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
    /// The sheet that's open waits here while something else is picked to go with it (0.64).
    private var waiting: GiveDraft?
    /// The record this is added to.
    private var with: UUID?
    @Published var arrived: GiveDraft?

    /// Another thing for the same sheet.
    func another(_ kind: AddKind?, for d: GiveDraft) {
        waiting = d
        draft = nil
        // The sheet is on its way out; a picker asked for now wouldn't open.
        Task { try? await Task.sleep(nanoseconds: 600_000_000); if let kind { adding = kind } else { paste() } }
    }
    /// A picker closed with nothing picked: the sheet comes back as it was.
    func pickerClosed() {
        guard adding == nil, let w = waiting else { return }
        Task { try? await Task.sleep(nanoseconds: 700_000_000); if adding == nil, draft == nil, let still = waiting, still.id == w.id { waiting = nil; draft = still } }
    }
    /// Something more for a record that's already here.
    func add(_ kind: AddKind?, to m: Meeting) {
        with = m.id
        project = nil
        if let kind { adding = kind } else { paste() }
    }

    func start(_ kind: AddKind?, about: AskAbout?) {
        waiting = nil; with = nil; missed = nil
        if case .project(let p) = about?.scope { project = p } else { project = nil }
        if let kind { adding = kind } else { paste() }
    }

    /// Someone said something outside a meeting (0.76): who, and their words.
    func someoneTold(about: AskAbout? = nil, who: String? = nil) {
        waiting = nil; with = nil; missed = nil
        var d = GiveDraft()
        d.byWord = true
        d.teller = who
        if case .project(let p) = about?.scope { d.project = p }
        draft = d
    }

    /// From a project's own page.
    func start(_ kind: AddKind?, project name: String) {
        waiting = nil; with = nil; missed = nil
        project = name
        if let kind { adding = kind } else { paste() }
    }

    private func paste() {
        if let picture = Platform.pasteboardPicture { _ = photo(picture); return }
        guard let s = Platform.pasteboardString, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { problem = "There's nothing to paste. Copy an email, some words or a picture first."; pickerClosed(); return }
        show(.words(s))
    }

    func photo(_ data: Data) -> Bool {
        guard let jpeg = PhotoStore.scaledJPEG(data) else { return false }
        var d = GiveDraft()
        d.photos = [jpeg]
        show(d)
        return true
    }

    /// Dropped on the page.
    func drop(_ d: GiveDraft) { waiting = nil; with = nil; project = nil; show(d) }
    /// Why one of several couldn't be read, said on the sheet.
    @Published var missed: String?

    func file(_ name: String, _ type: String, _ data: Data) -> Bool {
        guard let d = Self.draft(name, type, data) else { return false }
        if let p = d.problem { problem = p; pickerClosed(); return true }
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
            d.detail = o.detail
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
        if var w = waiting {
            waiting = nil
            w.others.append(d)
            d = w
        } else if draft != nil {
            // The sheet came back before a slow photo did.
            adding = nil
            arrived = d
            return
        } else {
            d.project = project
            d.with = with
        }
        // The picker is on its way out; a sheet asked for now wouldn't open.
        let wait = adding != nil
        adding = nil
        Task { if wait { try? await Task.sleep(nanoseconds: 600_000_000) }; draft = d }
    }
}

/// The ways something can be given. Nil pastes.
struct GiveKinds: View {
    let go: (AddKind?) -> Void
    var body: some View {
        Button { go(nil) } label: { Label("Paste", systemImage: "doc.on.clipboard") }
        if PhotoButton.hasCamera { Button { go(.camera) } label: { Label("Take a photo", systemImage: "camera") } }
        Button { go(.photo) } label: { Label("Choose a photo", systemImage: "photo") }
        Button { go(.file) } label: { Label("Choose a file", systemImage: "doc") }
    }
}

/// The + in the bar: paste, take or choose.
struct GivePlus: View {
    let about: AskAbout?
    /// Puts it in the box with the words (0.78).
    let attach: (AddKind?) -> Void
    /// Something to read and keep by itself. Nil: from here.
    var keep: ((AddKind?) -> Void)? = nil
    /// Talking, for who doesn't know that the box can be held (0.82).
    var talk: (() -> Void)? = nil
    var body: some View {
        Menu {
            if let talk { Section { Button(action: talk) { Label("Talk to Jonas", systemImage: "waveform"); Text("Or hold the box") } } }
            Section("Send with your message") { GiveKinds(go: attach) }
            Section("Give Jonas something to keep") {
                Menu { GiveKinds { k in if let keep { keep(k) } else { Give.shared.start(k, about: about) } } } label: { Label("Read it like a meeting", systemImage: "tray.and.arrow.down") }
                Button { Give.shared.someoneTold(about: about) } label: { Label("Someone told me\u{2026}", systemImage: "person.wave.2") }
            }
        } label: {
            Image(systemName: "plus").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.link)
                .frame(width: 32, height: 32).background(Circle().fill(Theme.track)).frame(width: 46).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Add a photo or file").accessibilityHint("Goes with your message, or is read and kept like a meeting")
        .help("Add a photo or file")
    }
}

/// On the app's first view: the pickers, the sheet, what he found, and (iPad and Mac) dropping something anywhere.
struct GiveHost: ViewModifier {
    let drops: Bool
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var give = Give.shared
    @State private var over = false

    /// Not plain text: the app's own cards are dragged as text.
    static let types: [UTType] = [.emailMessage, .pdf, .image, .fileURL]

    func body(content: Content) -> some View {
        content
            .modifier(GiveDrop(on: drops, types: Self.types, over: $over, take: take))
            .overlay { if over { DropPanel() } }
            .adding($give.adding, photo: { give.photo($0) }, file: { give.file($0, $1, $2) }, email: true)
            .onChange(of: give.adding) { was, now in if was != nil, now == nil { give.pickerClosed() } }
            .sheet(item: $give.draft) { d in GiveSheet(draft: d).environmentObject(store).sheetStyle() }
            #if os(iOS)
            .fullScreenCover(item: $give.checking) { c in SettleView(meetingID: c.id) { give.checking = nil }.environmentObject(store) }
            #else
            .sheet(item: $give.checking) { c in SettleView(meetingID: c.id) { give.checking = nil }.environmentObject(store).frame(minWidth: 860, minHeight: 640) }
            #endif
            .alert(give.problem ?? "", isPresented: Binding(get: { give.problem != nil }, set: { if !$0 { give.problem = nil } })) { Button("OK", role: .cancel) {} }
    }

    private func take(_ providers: [NSItemProvider]) -> Bool {
        let known = providers.compactMap { p in Self.types.first { p.hasItemConformingToTypeIdentifier($0.identifier) }.map { (p, $0) } }
        guard !known.isEmpty else { return false }
        // Several dropped at once stay together (0.64).
        Task { @MainActor in
            var got: [GiveDraft] = [], bad: String?
            for (p, type) in known.prefix(12) {
                guard let d = await Self.load(p, type) else { bad = Self.cant; continue }
                if let why = d.problem { bad = why } else { got.append(d.draft) }
            }
            guard var d = got.first else { give.problem = bad ?? Self.cant; return }
            d.others = Array(got.dropFirst())
            give.drop(d)
            if let bad { give.missed = bad }
        }
        return true
    }

    static func load(_ p: NSItemProvider, _ type: UTType) async -> (draft: GiveDraft, problem: String?)? {
        let name = p.suggestedName ?? ""
        if type == .fileURL {
            let url: URL? = await withCheckedContinuation { c in _ = p.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
            var out: (draft: GiveDraft, problem: String?)?
            if let url { _ = AddButton.read(url) { out = Give.draft($0, $1, $2); return out != nil } }
            return out
        }
        let data: Data? = await withCheckedContinuation { c in _ = p.loadDataRepresentation(forTypeIdentifier: type.identifier) { d, _ in c.resume(returning: d) } }
        let named = type == .emailMessage && !name.lowercased().hasSuffix(".eml") ? name + ".eml" : name
        return data.flatMap { Give.draft(named, type.identifier, $0) }
    }
    static let cant = "That couldn't be read. Emails, PDFs, Word, Excel, pictures and plain text work; save PowerPoint as PDF."
}

struct GiveDrop: ViewModifier {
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
    @State private var guessed = false
    @FocusState private var writing: Bool
    @ObservedObject private var give = Give.shared

    /// Everything that goes together, and one more.
    private var things: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !draft.byWord { PicLabel("GOES WITH THEM").padding(.bottom, 6) }
            ForEach(draft.byWord ? draft.others : draft.all) { d in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack(spacing: 12) {
                    if let p = d.photos.first, let image = PhotoThumb.image(p) { image.resizable().scaledToFill().frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small)).accessibilityHidden(true) } else { mark(d.symbol) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.named(d.name)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        if !d.under.isEmpty { Text(d.under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if draft.all.count > 1 || draft.byWord {
                        Button { withAnimation { draft = draft.without(d.id) } } label: { Image(systemName: "xmark").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.link).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Take out \(d.name)")
                    }
                }
                .padding(.vertical, 8).frame(minHeight: 56)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Menu { GiveKinds { give.another($0, for: draft) } } label: {
                HStack(spacing: 12) {
                    mark("plus")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(draft.byWord ? "Add a picture or a file" : "Add another").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(draft.byWord ? "A screenshot of the chat works" : "A file, a photo or pasted words").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8).frame(minHeight: 56).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func mark(_ symbol: String) -> some View {
        Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 38, height: 38)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.track)).accessibilityHidden(true)
    }

    /// One project or several: tap each.
    @ViewBuilder private var projects: some View {
        let all = store.products.map(\.name)
        if !all.isEmpty {
            let near = draft.projects + all.filter { !draft.projects.contains($0) }
            let shown = Array(near.prefix(max(3, draft.projects.count)))
            VStack(alignment: .leading, spacing: 8) {
                PicLabel("FOR")
                FlowButtons {
                    ForEach(shown, id: \.self) { n in
                        let on = draft.projects.contains(n)
                        Button { toggle(n) } label: { if on { Label(n, systemImage: "checkmark") } else { Text(n) } }
                            .buttonStyle(SmallButtonStyle(primary: on, compact: true)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if all.count > shown.count {
                        Menu("More") { ForEach(all.filter { !shown.contains($0) }, id: \.self) { n in Button(n) { toggle(n) } } }
                            .font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).accessibilityLabel("More projects")
                    }
                }
                Text(draft.projects.isEmpty ? "None picked: Jonas works it out." : guessed ? (draft.projects.count == 1 ? "I picked this one from what it says. Tap to change." : "I picked these from what they say. Tap to change.") : "Pick as many as it\u{2019}s for.")
                    .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func toggle(_ n: String) {
        guessed = false
        if draft.projects.contains(n) { draft.projects.removeAll { $0 == n } } else { draft.projects.append(n) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle(draft.byWord ? "Someone told me" : "Send to Jonas")
                    if let w = draft.with, let m = store.meeting(w) { Text("Stays with \(m.title)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                if draft.byWord { told } else { VStack(alignment: .leading, spacing: 8) {
                    PicLabel("YOUR WORDS")
                    TextField("What is this, and what should he know? (optional)", text: $draft.note, axis: .vertical).textFieldStyle(.plain).lineLimit(3...10).font(Theme.Pic.plain).focused($writing)
                        .padding(14).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(writing ? Theme.link : Theme.hairline, lineWidth: 1.5))
                        .contentShape(Rectangle()).onTapGesture { writing = true }
                } }
                things
                if let c = draft.short { Text(c).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                if let m = give.missed { Text("One wasn\u{2019}t added. \(m)").font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                projects
                if !likely.isEmpty || draft.about != nil || !store.openForGiving.isEmpty { goesWith }
            }
            .padding(20)
        }
        // Always in sight: under the edge of the sheet nobody knew it was there.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Button(action: read) { Text("Read it").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(draft.isEmpty || draft.byWord && draft.teller == nil)
                Text(Keychain.readAPIKey() == nil ? "It's kept, and read once your AI key is in Settings." : "It goes to the AI, as your meetings do.")
                    .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20).padding(.vertical, 12).background(Theme.ground)
        }
        .screenBackground()
        .presentationDetents(Platform.deviceWord == "iPad" ? [.large] : [.medium, .large])
        .onChange(of: give.arrived) { _, d in if let d { draft.others.append(d); give.arrived = nil } }
        .onAppear {
            guard !looked else { return }
            looked = true
            if draft.byWord { return }
            let open = store.openForGiving
            likely = GoesWith.best(draft.all.flatMap { [$0.email?.subject, $0.text] }.compactMap { $0 }.joined(separator: " "), from: draft.all.count == 1 ? draft.email?.from : nil, among: open.map { ($0.id, $0.title, $0.owner) }).compactMap { store.givenAbout($0) }
            if draft.about == nil { draft.about = likely.first }
            if draft.projects.isEmpty, let w = draft.with, let m = store.meeting(w) { draft.projects = MeetingLibrary.projects(of: m).filter { store.project(named: $0) != nil } }
            if draft.projects.isEmpty {
                draft.projects = draft.likelyAll(store.products.map { (project: $0.name, also: $0.aliases) })
                if let p = draft.about?.project.flatMap({ store.project(named: $0)?.name }), !draft.projects.contains(p) { draft.projects.insert(p, at: 0) }
                guessed = !draft.projects.isEmpty
            }
        }
    }

    /// Who it was, and what they said: typed, dictated or pasted (0.76).
    private var told: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                PicLabel("WHO TOLD YOU")
                let near = store.lately, shown = (draft.teller.map { [$0] } ?? []) + near.filter { $0 != draft.teller }
                FlowButtons {
                    ForEach(shown.prefix(6), id: \.self) { n in
                        let on = draft.teller == n
                        Button { draft.teller = on ? nil : n } label: { if on { Label(TeamName.short(n), systemImage: "checkmark") } else { Text(TeamName.short(n)) } }
                            .buttonStyle(SmallButtonStyle(primary: on, compact: true)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    WhoButton(title: "Who told you?", now: draft.teller, pick: { draft.teller = $0 }) { Text("Someone else").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44) }.buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                PicLabel("WHAT THEY SAID")
                TextField("In your words or theirs", text: $draft.text, axis: .vertical).textFieldStyle(.plain).lineLimit(4...14).font(Theme.Pic.plain).focused($writing)
                    .padding(14).frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(writing ? Theme.link : Theme.hairline, lineWidth: 1.5))
                    .contentShape(Rectangle()).onTapGesture { writing = true }
                WordButton("Paste what you copied") {
                    guard let s = Platform.pasteboardString?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
                    draft.text = String((draft.text.isEmpty ? s : draft.text + "\n" + s).prefix(GiveDraft.longest))
                }
            }
        }
    }

    /// The one item it's about, the project, or something else he picks.
    private var goesWith: some View {
        VStack(alignment: .leading, spacing: 0) {
            PicLabel("ABOUT ONE ITEM?").padding(.bottom, 4)
            let shown = likely + (draft.about.map { a in likely.contains { $0.id == a.id } ? [] : [a] } ?? [])
            ForEach(shown, id: \.id) { a in pick(a.title, a.id == likely.first?.id ? "Best match" : a.project ?? "", on: draft.about?.id == a.id) { draft.about = a; if let p = a.project, let page = store.project(named: p), !draft.projects.contains(page.name) { draft.projects.append(page.name) } } }
            pick("Nothing in particular", "", on: draft.about == nil) { draft.about = nil }
            Button("Something else") { choosing = true }.buttonStyle(.plain).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        .sheet(isPresented: $choosing) { ItemPicker { a in draft.about = a; if let p = a.project, let page = store.project(named: p), !draft.projects.contains(page.name) { draft.projects.append(page.name) }; choosing = false }.environmentObject(store).sheetStyle() }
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

    private func read() {
        guard let id = GivenReader.shared.give(draft, store: store) else { Give.shared.problem = "That couldn't be kept. It may be too big (32 MB at most)."; dismiss(); return }
        give.missed = nil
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

/// What someone told the user, and what they still didn't say (0.76, drawing 84): asked in one message, or left.
struct StillNotAnswered: View {
    let meeting: Meeting
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var worker = DayWorker.shared
    /// Over this page: it can be full screen, with the app's own sheet under it.
    @State private var telling: Tell?
    var body: some View {
        content.sheet(item: $telling) { t in
            TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle()
        }
    }

    @ViewBuilder private var content: some View {
        let list = store.work.answers.filter { $0.meetingID == meeting.id && !$0.answered && $0.state.isEmpty && $0.action == nil }
        if meeting.given?.told == true, let who = meeting.given?.from, !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PicLabel("STILL NOT ANSWERED")
                ForEach(list) { a in Text(store.named(a.question)).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                FlowButtons {
                    Button("Ask \(Tell.first(who)) \(list.count == 1 ? "this" : "these")") { ask(who, list) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Leave them open") { UndoCenter.shared.together("Left open") { list.forEach { store.dropAnswer($0) } } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else if meeting.given?.told == true, worker.listening.contains(meeting.id) {
            HStack(spacing: 10) { ProgressView(); Text("Checking what\u{2019}s still not answered").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
    }

    private func ask(_ who: String, _ list: [HeardAnswer]) {
        let lines = list.map { a in let q = a.question.trimmingCharacters(in: .whitespaces); return q.hasSuffix("?") ? q : q + "?" }
        let words = lines.count == 1 ? "\(Tell.first(who)), thanks for that. One more thing: \(Tell.lower(lines[0]))" : "\(Tell.first(who)), thanks for that. I still need these:\n" + lines.map { "- \($0)" }.joined(separator: "\n")
        var t = Tell(who: who, project: list[0].project, words: words, subject: list[0].project.isEmpty ? "A few questions" : "Questions on \(list[0].project)")
        t.done = {
            UndoCenter.shared.together("Asked \(Tell.first(who))") {
                for a in list {
                    if let p = store.project(named: a.project), let g = p.gaps.first(where: { GapMatch.similar($0, a.question) }) { store.setGap(g, .asked, in: p.name) }
                    store.markAnswer(a, "ask", "Asked")
                }
            }
        }
        telling = t
    }
}

extension MeetingStore {
    /// People the user was with lately, the latest first: who most likely told them something.
    var lately: [String] {
        var out: [String] = []
        for m in keptMeetings.prefix(12) {
            for n in (m.attendees ?? []).map(PersonName.clean) where !isMe(n) && n.contains(" ") && !out.contains(where: { KnowHow.plain($0) == KnowHow.plain(n) }) { out.append(n) }
            if out.count >= 6 { break }
        }
        return out.isEmpty ? Array(everyone.filter { !isMe($0) }.prefix(6)) : Array(out.prefix(6))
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
