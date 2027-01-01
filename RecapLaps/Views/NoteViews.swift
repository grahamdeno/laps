import SwiftUI

// Note this (0.53, drawing 42, approved 2026-12-29): the item the meeting is on, the note for its ticket written in seconds, the agenda, and every note afterward.

/// What a tap on a note does. On this device it changes the meeting; on the user's other device it goes over the link.
struct NoteDoing {
    /// Changed words, kept, or a question settled.
    var set: (UUID, ItemNote) -> Void
    /// Say it another way.
    var another: (UUID) -> Void
    /// It belongs to another item.
    var move: (UUID, UUID) -> Void
    /// "I'll ask" about something nobody said.
    var ask: (String) -> Void
    var retry: () -> Void
}

/// A number or a tick in a small box, in front of an item.
struct ItemMark: View {
    var words = ""
    var done = false
    var now = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).fill(done ? Theme.button : Color.clear)
            RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).strokeBorder(done ? Theme.button : now ? Theme.link : Theme.inkFaint, lineWidth: 2)
            if done { Pic(.check, 18, weight: 3, color: Theme.onButton) } else if now { Circle().fill(Theme.ink).frame(width: 6, height: 6) } else { Text(words).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.ink) }
        }
        .frame(width: 27, height: 27).dynamicTypeSize(...DynamicTypeSize.xLarge).accessibilityHidden(true)
    }
}

/// The items to change to, and one that isn't listed.
struct ItemChoices: View {
    let items: [MeetingItem]
    let current: UUID?
    let pick: (UUID) -> Void
    var body: some View {
        ForEach(items) { i in Button { pick(i.id) } label: { if i.id == current { Label(i.name, systemImage: "checkmark") } else { Text(i.name) } } }
    }
}

/// "On CR-12, Move the Orion database": under the wave where the agenda has no column.
struct ItemStrip: View {
    let items: [MeetingItem]
    let current: MeetingItem?
    let pick: (UUID) -> Void
    let name: () -> Void
    let agenda: () -> Void

    var body: some View {
        CalmMenu(key: items.map(\.name) + [current?.id.uuidString ?? ""]) {
            Section { ItemChoices(items: items, current: current?.id, pick: pick) }
            Section {
                Button(action: name) { Label("Another item", systemImage: "plus") }
                Button(action: agenda) { Label("Agenda", systemImage: "list.number") }
            }
        } face: {
            HStack(spacing: 8) {
                Text(current == nil ? "Agenda" : "On").font(Theme.Pic.subStrong).foregroundStyle(Theme.link)
                Text(current?.name ?? (items.count == 1 ? "1 item" : "\(items.count) items")).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Change").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .equatable()
        .buttonStyle(.plain)
        .accessibilityLabel(current.map { "On \($0.name). Change" } ?? "Agenda, \(items.count) items. Choose the one it's on")
    }
}

/// iPad and Mac: the agenda beside the meeting. Tap the item it's on.
struct AgendaColumn: View {
    let items: [MeetingItem]
    let current: UUID?
    let pick: (UUID) -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PicLabel("AGENDA")
                Spacer()
                Button(action: open) { Image(systemName: "pencil").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).padding(.vertical, -14).accessibilityLabel("Fix the agenda")
            }
            // A short list takes only its own height, so what's under it follows on.
            if items.count > 6 { ScrollView { rows }.scrollBounceBehavior(.basedOnSize) } else { rows.fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { i in
                Button { pick(i.id) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ItemMark(done: i.note != nil && i.id != current, now: i.id == current)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(i.name).font(Theme.Pic.button).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            if i.id == current { Text("Now").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) } else if let n = i.note { Text(n.decision).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.leading) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44, alignment: .top).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Says the meeting is on this item").accessibilityAddTraits(i.id == current ? .isSelected : [])
            }
        }
    }
}

/// The words of a note: when, what was decided, the lines. Tap one to change it.
struct NoteWords: View {
    let note: ItemNote
    let stamp: String
    /// Nil: only to read.
    var change: ((ItemNote) -> Void)?
    @State private var editing: Editing?
    @State private var words = ""
    @FocusState private var typing: Bool
    private struct Editing: Equatable { var line: Int? }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(stamp.uppercased()).font(Theme.Pic.label).tracking(0.26).foregroundStyle(Theme.inkSecondary)
            if editing == Editing(line: nil) { editor } else { piece(nil, note.decision) { Text(note.decision).font(Theme.Pic.question).foregroundStyle(Theme.ink) } }
            ForEach(Array(note.lines.enumerated()), id: \.offset) { i, l in
                if editing == Editing(line: i) { editor } else {
                    piece(i, l) {
                        HStack(alignment: .firstTextBaseline, spacing: 11) {
                            Circle().fill(Theme.pink).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                            Text(l).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
        }
        // Written again meanwhile: the line being changed isn't there any more.
        .onChange(of: note) { _, _ in editing = nil }
    }

    /// The whole line, where it stands.
    private var editor: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField(editing?.line == nil ? "What was decided" : "The line", text: $words, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.plain).lineLimit(1...5).focused($typing)
                .returnSends($words, save)
                .padding(12).frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.link, lineWidth: 1.5))
                .onAppear { typing = true }
            FlowButtons {
                Button("Save", action: save).buttonStyle(SmallButtonStyle(primary: true, compact: true))
                if editing?.line != nil { Button("Take it out") { words = ""; save() }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                Button("Cancel") { editing = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
        }
    }

    @ViewBuilder private func piece<C: View>(_ line: Int?, _ text: String, @ViewBuilder _ content: () -> C) -> some View {
        let c = content().multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        if change == nil { c } else {
            Button { words = text; editing = Editing(line: line) } label: { c.frame(minHeight: 32).contentShape(Rectangle().inset(by: -4)) }
                .buttonStyle(.plain).accessibilityHint("Changes it")
        }
    }

    private func save() {
        guard let e = editing else { return }
        var n = note
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = e.line {
            guard n.lines.indices.contains(i) else { return }
            if t.isEmpty { n.lines.remove(at: i) } else { n.lines[i] = t }
        } else {
            guard !t.isEmpty else { return }
            // The user wrote what was decided.
            if t != n.decision { n.undecided = nil }
            n.decision = t
        }
        editing = nil
        if n != note { change?(n) }
    }
}

/// The note being written or just written: the item, the words, what nobody said, Keep it.
struct NoteCard: View {
    let item: MeetingItem?
    let items: [MeetingItem]
    let meeting: String
    let day: Date
    let writing: Bool
    let problem: String?
    let doing: NoteDoing
    /// iPad's column names the item above the card.
    var column = false
    /// After the meeting nobody can be asked there and then.
    var over = false
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                if column { PicLabel(over ? "CHANGE THE NOTE" : item.map { "NOTE FOR \($0.short.uppercased())" } ?? "NOTE").frame(maxWidth: .infinity, alignment: .leading) }
                else { Text(item?.name ?? "Note").font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading) }
                if let item, items.count > 1, !writing {
                    Menu("Change") { ItemChoices(items: items, current: item.id) { to in if to != item.id { doing.move(item.id, to) } } }
                        .font(Theme.Pic.subStrong).tint(Theme.link).fixedSize().frame(minHeight: 44).padding(.vertical, -12).accessibilityLabel("Change which item this is for")
                }
                if column { Button(action: close) { Image(systemName: "xmark").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).padding(-12).accessibilityLabel("Close the note") }
            }
            if writing {
                VStack(alignment: .leading, spacing: 10) {
                    JonasWave(mood: .thinking).frame(height: 70)
                    Text("Writing it").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently)
            } else {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                    Button("Try again", action: doing.retry).buttonStyle(SmallButtonStyle(primary: false))
                }
                if let item, let n = item.note { written(item, n) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: writing)
    }

    @ViewBuilder private func written(_ item: MeetingItem, _ n: ItemNote) -> some View {
        let words = NoteWords(note: n, stamp: ItemNote.stamp(meeting, day)) { doing.set(item.id, $0) }
        if column { words.glassCard() } else { words }
        if n.isUndecided {
            asks("NOT DECIDED", "Is this approved, denied or held until next time?") {
                ForEach(["Approved", "Denied", "Held"], id: \.self) { d in
                    Button(d) { var m = n; m.decision = d == "Held" ? "Held until next time" : d; m.undecided = nil; doing.set(item.id, m) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        } else if let q = n.missing {
            asks("NOBODY SAID", q) {
                Button(over ? "Ask next time" : "I\u{2019}ll ask") { doing.ask(q); settle(item, n) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint(over ? "Kept with what you saved to raise later" : "Adds it to your notes")
                Button("Leave it out") { settle(item, n) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        if !column { Text("Tap a line to change it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        FlowButtons {
            Button("Keep it") { var m = n; m.kept = true; doing.set(item.id, m); close() }.buttonStyle(SmallButtonStyle(primary: true))
            Button("Say it another way") { doing.another(item.id) }.buttonStyle(SmallButtonStyle(primary: false))
        }
        if column { Text(over ? "Tap a line to change it." : "Tap a line to change it. Your own notes are under this.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
    }

    private func settle(_ item: MeetingItem, _ n: ItemNote) { var m = n; m.missing = nil; doing.set(item.id, m) }

    private func asks<B: View>(_ label: String, _ question: String, @ViewBuilder _ buttons: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(Theme.Pic.label).tracking(0.26).foregroundStyle(Theme.warning)
            Text(question).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            FlowButtons { buttons() }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.warning, lineWidth: 1.5))
    }
}

/// The note as a sheet, on iPhone.
struct ItemNoteSheet<Card: View>: View {
    @ViewBuilder let card: Card
    var body: some View {
        ScrollView { card.padding(20).padding(.top, 8) }
            .scrollBounceBehavior(.basedOnSize)
            .screenBackground()
            .presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
            .environment(\.colorScheme, .dark)
            .sheetStyle()
    }
}

/// Note this, between Brief me and Ask.
struct NoteThisButton: View {
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text("Note this").font(Theme.Pic.buttonWide).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Theme.ink).padding(.horizontal, 15).frame(minHeight: 58)
                .floating(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.link, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .accessibilityHint("Writes the note for the item being talked about")
    }
}

// MARK: The agenda

/// The agenda: given as a photo, a file or pasted words, then a list to fix. Before a meeting it can start it; during one it changes what's there.
struct AgendaSheet: View {
    let title: String
    let when: String
    let save: ([MeetingItem]) -> Void
    var start: (() -> Void)?
    @State private var items: [MeetingItem]
    @State private var fixing = false
    @State private var adding: AddKind?
    @State private var from = ""
    @State private var reading = false
    @State private var problem: String?
    @State private var typed = ""
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    init(title: String, when: String, items: [MeetingItem], save: @escaping ([MeetingItem]) -> Void, start: (() -> Void)? = nil) {
        self.title = title; self.when = when; self.save = save; self.start = start
        _items = State(initialValue: items)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle(title)
                    if !when.isEmpty { Text(when).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                if reading {
                    JonasWave(mood: .thinking).frame(height: 110)
                    Text("Reading it").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                } else if items.isEmpty, !fixing {
                    Text("Give him the agenda").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    FlowButtons {
                        if PhotoButton.hasCamera { Button("Take a photo") { adding = .camera }.buttonStyle(SmallButtonStyle(primary: true)) }
                        Button("Choose a photo") { adding = .photo }.buttonStyle(SmallButtonStyle(primary: false))
                        Button("Paste") { paste() }.buttonStyle(SmallButtonStyle(primary: false))
                        Button("Choose a file") { adding = .file }.buttonStyle(SmallButtonStyle(primary: false))
                        Button("Type it") { fixing = true; typing = true }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                } else {
                    Text(items.count == 1 ? "1 item on the agenda" : "\(items.count) items on the agenda").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    list
                }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                Text("\(from.isEmpty ? "" : "Read from your \(from). ")No agenda? He goes by the numbers people say, or you tell him.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20).padding(.top, 8).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) { bar }
        .adding($adding, photo: { give($0, "") }, file: { give($2, $0) })
        .interactiveDismissDisabled(reading)
    }

    private var bar: some View {
        HStack(spacing: 10) {
            if let start, !fixing {
                Button { save(clean); dismiss(); start() } label: { Text("Start").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                if !items.isEmpty { Button("Fix the list") { fixing = true }.buttonStyle(SmallButtonStyle(primary: false)) }
            } else {
                Button { add(); if fixing, start != nil { fixing = false; items = clean; save(items) } else { save(clean); dismiss() } } label: { Text("Done").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
                if start == nil, !items.isEmpty, !fixing { Button("Fix the list") { fixing = true }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
        }
        .disabled(reading)
        .padding(.horizontal, 20).padding(.vertical, 10).frame(maxWidth: 640).frame(maxWidth: .infinity).background(Theme.ground)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                HStack(spacing: 12) {
                    ItemMark(words: "\(n + 1)", done: i.note != nil)
                    if fixing {
                        TextField("Number and name", text: Binding(get: { items.first { $0.id == i.id }?.name ?? "" }, set: { rename(i.id, $0) })).textFieldStyle(.plain).font(Theme.Pic.button)
                            .frame(minHeight: 44)
                        // One already talked about stays: its note would go with it.
                        if i.note == nil, i.talked == nil {
                            Button { items.removeAll { $0.id == i.id } } label: { Image(systemName: "minus.circle").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain).padding(.trailing, -10).accessibilityLabel("Remove \(i.name)")
                        }
                    } else { Text(i.name).font(Theme.Pic.button).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading) }
                }
            }
            if fixing {
                if !items.isEmpty { Rectangle().fill(Theme.hairline).frame(height: 1) }
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 27)
                    TextField("CR-12 and its name", text: $typed).textFieldStyle(.plain).font(Theme.Pic.button).focused($typing).submitLabel(.next).onSubmit { add(); typing = true }.frame(minHeight: 44)
                }
            }
        }
        .glassCard()
    }

    /// The number is worked out again from the words as they are when the list is saved, so typing isn't fought.
    private func rename(_ id: UUID, _ text: String) {
        guard let k = items.firstIndex(where: { $0.id == id }) else { return }
        items[k].number = nil
        items[k].title = text
    }
    private var clean: [MeetingItem] {
        items.compactMap { i in
            guard i.number == nil else { return i }
            guard let read = AgendaText.item(i.title) else { return nil }
            var out = i
            out.number = read.number
            out.title = read.title
            return out
        }
    }
    private func add() {
        if let i = AgendaText.item(typed), items.count < AgendaText.most { items.append(i) }
        typed = ""
    }

    private func paste() {
        if let p = Platform.pasteboardPicture { _ = give(p, ""); return }
        take(AgendaText.items(Platform.pasteboardString ?? ""), "", "There's no agenda to paste. Copy it first.")
    }

    private func give(_ data: Data, _ name: String) -> Bool {
        guard let d = Give.draft(name, "", data) else { return false }
        if let p = d.problem { problem = p; return true }
        if !d.draft.text.isEmpty { take(AgendaText.items(d.draft.text), "file", "No agenda was found in it."); return true }
        let image = d.draft.photos.first.map { BriefImage(label: "The agenda", jpeg: $0) } ?? d.draft.files.first.map { BriefImage(label: "The agenda", jpeg: $0.data, mediaType: "application/pdf") }
        guard let image else { return false }
        guard let client = ClaudeClient.current() else { problem = ClaudeError.noKey.userMessage; return true }
        reading = true
        problem = nil
        Task {
            do { take(AgendaPrompt.parse(try await client.send(AgendaPrompt.request(image))), d.draft.photos.isEmpty ? "file" : "photo", "No agenda was found in it. Try a clearer picture, or type it.") }
            catch { problem = ClaudeClient.message(for: error) }
            reading = false
        }
        return true
    }

    private func take(_ found: [MeetingItem], _ what: String, _ none: String) {
        problem = found.isEmpty ? none : nil
        guard !found.isEmpty else { return }
        items = AgendaText.merged(found, over: items)
        from = what
    }
}

extension View {
    /// "Another item": its number or a few words.
    func namingItem(_ on: Binding<Bool>, _ text: Binding<String>, done: @escaping (String) -> Void) -> some View {
        alert("Which item?", isPresented: on) {
            TextField("CR-19, or a few words", text: text)
            Button("Use it") { done(text.wrappedValue); text.wrappedValue = "" }
            Button("Cancel", role: .cancel) { text.wrappedValue = "" }
        }
    }
}

// MARK: Afterward

/// A meeting that just ended: its notes first when it had any items, then what changed.
struct AfterMeeting: View {
    let meetingID: UUID
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var seen = false
    /// The steps are open on the iPad or Mac that was following (0.76). "Do it here" brings them back to this iPhone.
    @State private var here = false
    private var elsewhere: String? { Demo.isOn && Demo.screen == "p-on-mac" ? "Mac" : DeviceLink.shared.wentTo.flatMap { $0.meeting == meetingID ? $0.device : nil } }
    var body: some View {
        if !here, let d = elsewhere {
            VStack(alignment: .leading, spacing: 14) {
                Text(store.meeting(meetingID)?.title ?? "The meeting").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text("It\u{2019}s on your \(d)").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text("What changed opens there when the summary is ready. It will be on Today too.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { here = true } label: { Text("Do it here").frame(maxWidth: .infinity) }.buttonStyle(SmallButtonStyle(primary: false))
                Button(action: done) { Text("Close").frame(maxWidth: .infinity) }.buttonStyle(SmallButtonStyle(primary: true))
            }
            .padding(28).frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity)
            .screenBackground().environment(\.colorScheme, .dark)
        } else { steps }
    }

    @ViewBuilder private var steps: some View {
        // Only when the meeting got to one of them: a list nobody talked about has no notes to show (0.74).
        if !seen, (store.meeting(meetingID)?.items ?? []).contains(where: { $0.note != nil || $0.talked != nil }) {
            ItemNotesView(meetingID: meetingID, next: { seen = true }).screenBackground().environment(\.colorScheme, .dark)
        } else { SettleView(meetingID: meetingID, done: done) }
    }
}

/// Every item with its note, and those that have none. Email them, copy them, or write one that's missing.
struct ItemNotesView: View {
    let meetingID: UUID
    /// Right after the meeting: on to what changed.
    var next: (() -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = NoteWriter.shared
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular && (width == 0 || width >= 700) }
    #else
    private var wide: Bool { width == 0 || width >= 700 }
    #endif
    /// Two columns only where both have room: right after a meeting it's in a narrow window on the Mac (0.74).
    @State private var width: CGFloat = 0
    @State private var chosen: UUID?
    @State private var opened: Opened?
    @State private var changing = false
    @State private var saying: Opened?
    @State private var copied: UUID?
    @State private var copiedAll = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    /// Dark right after a meeting, like the page it opens over.
    @Environment(\.colorScheme) private var scheme
    private struct Opened: Identifiable { let id: UUID }

    var body: some View {
        if let m = store.meeting(meetingID) {
            let items = m.items ?? []
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 34) {
                        ScrollView { VStack(alignment: .leading, spacing: 14) { head(m, items); rows(m, items); missing(m, items); buttons(m, items) } }.frame(maxWidth: 470)
                        ScrollView { VStack(alignment: .leading, spacing: 14) { beside(m, items) }.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    .padding(.horizontal, 44).padding(.top, 32).frame(maxWidth: 1200).frame(maxWidth: .infinity)
                } else {
                    ScrollView { VStack(alignment: .leading, spacing: 14) { head(m, items); rows(m, items); missing(m, items)
                        Text("The email has each note under its number, ready to paste into the ticket.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.padding(18) }
                        .safeAreaInset(edge: .bottom) { buttons(m, items).padding(.horizontal, 18).padding(.vertical, 10).background(Theme.ground) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 == "Not sent" ? nil : $0 + "." })
            .sheet(item: $opened) { o in ItemNoteSheet { card(m, o.id) { opened = nil } } }
            .sheet(item: $saying) { o in if let i = items.first(where: { $0.id == o.id }) { SaidAbout(meeting: m, item: i).environment(\.colorScheme, scheme).sheetStyle() } }
            .onDisappear { writer.problem = nil }
        }
    }

    private func head(_ m: Meeting, _ items: [MeetingItem]) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                BigTitle(items.count == 1 ? "Notes for 1 item" : "Notes for \(items.count) items", wide: wide)
                Text(ItemNote.stamp(m.title, m.startedAt)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            if let next { Button("Next", action: next).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityHint("Shows what changed in this meeting") }
        }
    }

    /// What's under an item: its decision, or that it has no note.
    static func under(_ i: MeetingItem, _ end: Date) -> (words: String, warn: Bool) {
        if let n = i.note { return (n.isUndecided ? "No decision recorded" : n.decision, n.isUndecided) }
        guard let min = i.minutes(until: end) else { return ("Not talked about", false) }
        return ("Talked about for \(min) \(min == 1 ? "minute" : "minutes"), no note", true)
    }

    private func rows(_ m: Meeting, _ items: [MeetingItem]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                let u = Self.under(i, m.endedAt ?? Date())
                if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                Button { if wide { chosen = i.id; changing = false } else if i.note != nil { opened = Opened(id: i.id) } else { saying = Opened(id: i.id) } } label: {
                    HStack(spacing: 12) {
                        ItemMark(words: "\u{2013}", done: i.note != nil)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(i.name).font(Theme.Pic.button).foregroundStyle(Theme.ink)
                            Text(u.words).font(Theme.Pic.sub).foregroundStyle(u.warn ? Theme.warning : Theme.inkSecondary)
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(wide && i.id == shown(items)?.id ? .isSelected : [])
            }
        }
        .glassCard()
    }

    @ViewBuilder private func missing(_ m: Meeting, _ items: [MeetingItem]) -> some View {
        if let i = items.first(where: { $0.note == nil && $0.talked != nil }) {
            if writer.writing != nil { HStack(spacing: 10) { ProgressView(); Text("Writing it").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 49) }
            else { Button("Write the one for \(i.short)") { write(i.id) }.buttonStyle(SmallButtonStyle(primary: false)) }
        }
        if let p = writer.problem ?? notice { Text(p).font(Theme.Pic.sub).foregroundStyle(writer.problem == nil ? Theme.ink : Theme.warning).fixedSize(horizontal: false, vertical: true) }
    }

    private func write(_ id: UUID) {
        chosen = id
        Task { await writer.write(id, in: meetingID, store: store); if !wide, writer.problem == nil { opened = Opened(id: id) } }
    }

    private func buttons(_ m: Meeting, _ items: [MeetingItem]) -> some View {
        HStack(spacing: 10) {
            Button { mail = OutgoingMail(to: AppSettings.workEmail.isEmpty ? [] : [AppSettings.workEmail], subject: "Notes: " + ItemNote.stamp(m.title, m.startedAt), body: m.itemNotesText) } label: {
                Text("Email me the notes").frame(maxWidth: wide ? nil : .infinity)
            }
            .buttonStyle(SmallButtonStyle(primary: true))
            Button(copiedAll ? "Copied" : wide ? "Copy all" : "Copy") { Platform.pasteboardString = m.itemNotesText; copiedAll = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
        }
        .disabled(!items.contains { $0.note != nil })
    }

    private func shown(_ items: [MeetingItem]) -> MeetingItem? { items.first { $0.id == chosen } ?? items.first { $0.note != nil } ?? items.first }

    @ViewBuilder private func beside(_ m: Meeting, _ items: [MeetingItem]) -> some View {
        if let i = shown(items) {
            PicLabel(i.name.uppercased())
            if writer.writing == i.id || changing { card(m, i.id) { changing = false } }
            else if let n = i.note {
                VStack(alignment: .leading, spacing: 14) {
                    NoteWords(note: n, stamp: ItemNote.stamp(m.title, m.startedAt))
                    if let line = Self.from(i, n) {
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                        Text(line).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(8).glassCard()
                FlowButtons {
                    Button(copied == i.id ? "Copied" : "Copy this one") { Platform.pasteboardString = n.text(m.title, m.startedAt); copied = i.id; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
                    if i.talked != nil { Button("See what was said") { saying = Opened(id: i.id) }.buttonStyle(SmallButtonStyle(primary: false)) }
                    Button("Change it") { changing = true }.buttonStyle(SmallButtonStyle(primary: false))
                }
            } else {
                Text(Self.under(i, m.endedAt ?? Date()).words + ".").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    if i.talked != nil {
                        Button("Write it") { write(i.id) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(writer.writing != nil)
                        Button("See what was said") { saying = Opened(id: i.id) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
        }
    }

    /// "From 10:02 to 10:15. Security: …"
    static func from(_ i: MeetingItem, _ n: ItemNote) -> String? {
        let time = i.talked?.first.flatMap { a in i.talked?.last?.to.map { "From \(a.from.clock) to \($0.clock)." } }
        let words = n.heard.map { (n.who.map { "\($0): " } ?? "") + "\u{201C}\($0)\u{201D}" }
        let out = [time, words].compactMap { $0 }.joined(separator: " ")
        return out.isEmpty ? nil : out
    }

    private func card(_ m: Meeting, _ id: UUID, close: @escaping () -> Void) -> some View {
        NoteCard(item: m.items?.first { $0.id == id }, items: m.items ?? [], meeting: m.title, day: m.startedAt, writing: writer.writing == id, problem: writer.problem,
                 doing: NoteDoing(set: { i, n in store.changeItems(meetingID, "Changed the note") { list in if let k = list.firstIndex(where: { $0.id == i }) { list[k].note = n } } },
                                  another: { i in Task { await writer.write(i, in: meetingID, store: store) } },
                                  move: { a, b in store.changeItems(meetingID, "Moved the note") { $0.move(a, to: b) }; chosen = b; if opened != nil { opened = Opened(id: b) } },
                                  ask: { q in store.saveForLater(q, in: meetingID) },
                                  retry: { Task { await writer.write(id, in: meetingID, store: store) } }), column: wide, over: true, close: close)
    }
}

/// The part of the transcript about one item.
struct SaidAbout: View {
    let meeting: Meeting
    let item: MeetingItem
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                let words = meeting.words(about: item)
                ReadingText(words.isEmpty ? "Nothing was heard about it." : words.joined(separator: "\n\n"), .body).padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground().navigationTitle(item.short).inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension MeetingStore {
    func saveForLater(_ q: String, in id: UUID) {
        guard var m = meeting(id), m.savedForLater?.contains(q) != true else { return }
        m.savedForLater = (m.savedForLater ?? []) + [q]
        save(m)
    }
}
