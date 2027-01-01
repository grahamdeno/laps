import CoreTransferable
import SwiftUI

// Maps (0.15, approved 2026-12-25): Jonas asks, the user decides, and the drawing grows beside the talk. Every change has Undo.

extension MeetingStore {
    func map(_ id: UUID) -> WorkMap? { mapBook.maps.first { $0.id == id } }

    /// Saves a map as one change. Undo takes out only that change, whatever came after it.
    func saveMap(_ map: WorkMap, label: String) {
        var now = map
        now.updatedAt = Date()
        now.turns = Array(now.turns.suffix(40))
        now.tidy()
        let was = self.map(map.id), saved = now
        guard was != saved else { return }
        changeMaps { b in if let i = b.maps.firstIndex(where: { $0.id == saved.id }) { b.maps[i] = saved } else { b.maps.append(saved) } }
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeMaps { b in
                guard let i = b.maps.firstIndex(where: { $0.id == saved.id }) else { return }
                guard let was else { b.maps.remove(at: i); return }
                var back = WorkMap.merge(mine: b.maps[i], theirs: was, base: saved, preferMine: true)
                back.updatedAt = Date()
                b.maps[i] = back
            }
        }
    }

    /// What was said, kept with the map without an Undo of its own.
    func keepTurns(_ id: UUID, _ change: (inout WorkMap) -> Void) {
        changeMaps { b in
            guard let i = b.maps.firstIndex(where: { $0.id == id }) else { return }
            change(&b.maps[i])
            b.maps[i].turns = Array(b.maps[i].turns.suffix(40))
            b.maps[i].updatedAt = Date()
        }
    }

    func deleteMap(_ id: UUID) {
        guard let was = map(id) else { return }
        changeMaps { $0.maps.removeAll { $0.id == id } }
        UndoCenter.shared.record("Deleted \(was.title)") { [weak self] in
            self?.changeMaps { b in if !b.maps.contains(where: { $0.id == id }) { b.maps.append(was) } }
        }
    }

    /// A new map, or the organization already started.
    func startMap(_ kind: WorkMap.Kind, title: String) -> UUID? {
        if kind == .organization {
            if let m = mapBook.maps.first(where: { $0.kind == .organization }) { return m.id }
            let m = WorkMap.organization(knowHow.areas, people: people)
            saveMap(m, label: "Started your organization")
            return m.id
        }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let m = mapBook.maps.first(where: { $0.kind == .process && $0.title.caseInsensitiveCompare(t) == .orderedSame }) { return m.id }
        let m = WorkMap(kind: .process, title: String(t.prefix(60)))
        saveMap(m, label: "Started \(m.title)")
        return m.id
    }
}

// MARK: Every map

struct MapsView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var naming = false
    @State private var typed = ""
    @State private var ideas: [MapPrompt.Idea] = []
    @State private var looking = false
    @State private var problem: String?

    var body: some View {
        // The organization is in Explain my work (0.32); here are the pieces of work, the ones changed last first.
        let maps = store.mapBook.maps.filter { $0.kind == .process }.sorted { $0.updatedAt > $1.updatedAt }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle("How work runs", "Jonas asks, you decide.")
                ForEach(maps) { m in
                    Button { push(.map(m.id)) } label: {
                        PlaceRow(title: m.title, detail: Self.line(m), symbol: m.kind == .organization ? "person.3" : "arrow.triangle.turn.up.right.diamond")
                    }
                    .buttonStyle(.plain)
                }
                DeskCard(title: "HOW A PIECE OF WORK RUNS") {
                    Text("Name something your team does again and again, and Jonas asks you through it.").font(Theme.callout).foregroundStyle(Theme.ink)
                    ForEach(ideas) { i in
                        Button { start(i.title) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(i.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                                Text(i.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    FlowButtons {
                        Button("Name one") { typed = ""; naming = true }.buttonStyle(SmallButtonStyle(primary: true))
                        Button(looking ? "Looking…" : "What should I map?") { Task { await suggest() } }.buttonStyle(SmallButtonStyle(primary: false)).disabled(looking || store.keptMeetings.isEmpty)
                    }
                    if let problem { Text(problem).font(Theme.caption).foregroundStyle(Theme.warning) }
                    Text("What should I map? sends your recent meeting summaries to the AI once.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .deskPageTitle("How work runs")
        .alert("What do you want to map?", isPresented: $naming) {
            TextField("Bringing on a customer", text: $typed)
            Button("Start") { start(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private static func when(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? "today" : ShelfView.day(d) }

    static func line(_ m: WorkMap) -> String {
        let n = m.boxes.count, bare = m.kind == .process ? m.boxes.filter { ($0.area ?? "").isEmpty }.count : 0
        let what = m.kind == .organization ? "\(n) \(n == 1 ? "person" : "people")" : "\(n) \(n == 1 ? "step" : "steps")"
        let open = bare > 0 ? "\(bare) with nobody named" : m.toConfirm > 0 ? "\(m.toConfirm) to confirm" : nil
        return [what, open, "changed " + when(m.updatedAt)].compactMap { $0 }.joined(separator: ", ")
    }

    private func start(_ t: String) { if let id = store.startMap(.process, title: t) { push(.map(id)) } }

    private func suggest() async {
        guard !looking else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        looking = true
        problem = nil
        defer { looking = false }
        do {
            ideas = MapPrompt.parseIdeas(try await client.send(MapPrompt.ideas(store.keptMeetings, known: store.mapBook.maps.map(\.title))))
            if ideas.isEmpty { problem = "Nothing stood out in your meetings yet. Name one yourself." }
        } catch { problem = ClaudeClient.message(for: error) }
    }
}

// MARK: One map

struct MapPage: View {
    let id: UUID
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = VoiceTalk()
    @State private var text = ""
    @State private var working = false
    @State private var room: CGFloat = 0
    @State private var problem: String?
    @State private var queued: String?
    @State private var editing: WorkMap.Box?
    @State private var renaming = false
    @State private var typed = ""
    @State private var adding = false
    @State private var talk = true

    var body: some View {
        Group {
            if let m = store.map(id) {
                if wide {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 14) { head(m); drawing(m); foot(m) }.padding(24)
                        Rectangle().fill(Theme.hairline).frame(width: 0.5)
                        chat(m).frame(width: 370).background(Theme.surface)
                    }
                } else {
                    GeometryReader { geo in
                        VStack(alignment: .leading, spacing: 10) {
                            head(m).padding(.horizontal, 16)
                            drawing(m).frame(height: geo.size.height * (talk ? 0.42 : 0.72)).padding(.horizontal, 16)
                            foot(m).padding(.horizontal, 16)
                            chat(m)
                        }
                    }
                }
            } else {
                Text("This map was deleted.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .screenBackground()
        .deskPageTitle(store.map(id)?.title ?? "Map")
        .onDisappear { queued = nil; voice.cancel() }
        .sheet(item: $editing) { b in MapBoxSheet(mapID: id, box: b).environmentObject(store).sheetStyle() }
        .alert("Rename the map", isPresented: $renaming) {
            TextField("Name", text: $typed)
            Button("Rename") {
                let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, var m = store.map(id) { m.title = String(t.prefix(60)); store.saveMap(m, label: "Renamed to \(m.title)") }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(store.map(id)?.kind == .organization ? "Add someone" : "Add a step", isPresented: $adding) {
            TextField(store.map(id)?.kind == .organization ? "Name" : "What happens", text: $typed)
            Button("Add") { add(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func head(_ m: WorkMap) -> some View {
        HStack(alignment: .top, spacing: 8) {
            deskTitle(m.title, MapsView.line(m))
            Spacer(minLength: 8)
            Menu {
                ShareLink(item: MapPicture(map: m), preview: SharePreview(m.title)) { Label("Picture", systemImage: "photo") }
                ShareLink(item: MapPDF(map: m), preview: SharePreview(m.title)) { Label("PDF", systemImage: "doc.richtext") }
                Button { Platform.pasteboardString = m.mermaid; problem = nil; notice("Copied as Mermaid. Paste it into Confluence, GitHub or another tool that draws it.") } label: { Label("Copy as Mermaid", systemImage: "chevron.left.forwardslash.chevron.right") }
            } label: { Text("Share").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised)) }
            .disabled(m.boxes.isEmpty)
            Menu {
                Button { typed = ""; adding = true } label: { Label(m.kind == .organization ? "Add someone" : "Add a step", systemImage: "plus") }
                if m.toConfirm > 0 { Button { confirmAll(m) } label: { Label("Everything dashed is right", systemImage: "checkmark") } }
                Button { typed = m.title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) { store.deleteMap(id); dismiss() } label: { Label("Delete the map", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle").font(Theme.iconLarge).foregroundStyle(Theme.accentText).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("More for \(m.title)")
        }
    }

    private func drawing(_ m: WorkMap) -> some View {
        MapDrawing(map: m, wide: wide, open: { editing = $0 }, move: { who, boss in
            guard var now = store.map(id), let a = now.box(who), let b = now.box(boss), who != boss, !now.reaches(who, boss) else { return }
            now.link(boss, who, sure: true)
            store.saveMap(now, label: "\(a.title) works for \(b.title)")
        })
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    @ViewBuilder private func foot(_ m: WorkMap) -> some View {
        HStack {
            if !m.boxes.isEmpty {
                let how = m.kind == .organization ? "Tap someone to change them, or drag them onto who they work for." : "Tap a step to change it."
                Text(m.toConfirm > 0 ? "Dashed: not confirmed yet. \(how)" : how)
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: 0)
            if !wide {
                Button(talk ? "Bigger" : "Smaller") { withAnimation { talk.toggle() } }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    .accessibilityLabel(talk ? "Make the map bigger" : "Make the map smaller")
            }
        }
    }

    // MARK: The talk

    private func chat(_ m: WorkMap) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if m.turns.isEmpty { starter(m) }
                        let cut = m.turns.lastIndex(where: \.mine) ?? m.turns.count
                        said(Array(m.turns[..<cut]), m)
                        // What was said last, and the answer to it, fill the space from the top (0.78).
                        VStack(alignment: .leading, spacing: 12) {
                            said(Array(m.turns[cut...]), m)
                            if working { WorkingLine(text: "Working out what to ask").id("working") }
                            if let problem {
                                Text(problem).font(Theme.callout).foregroundStyle(Theme.warning)
                                if m.turns.last?.mine == true, !working { Button("Try again") { ask(spoken: false) }.buttonStyle(SmallButtonStyle(primary: true)) }
                            }
                        }
                        .modifier(AskStage(on: cut < m.turns.count, height: room)).id("newest")
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                .onChange(of: m.turns.count) { _, _ in Task { try? await Task.sleep(nanoseconds: 60_000_000); withAnimation { proxy.scrollTo("newest", anchor: .top) } } }
            }
            if !m.choices.isEmpty, !working, m.turns.last?.mine == false {
                FlowButtons {
                    ForEach(m.choices, id: \.self) { c in Button(c) { send(c) }.buttonStyle(SmallButtonStyle(primary: c == m.choices.first)) }
                    if !m.choices.contains("Not sure") { Button("Not sure") { send("Not sure") }.buttonStyle(SmallButtonStyle(primary: false)) }
                }
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            VoiceStatus(voice: voice)
            bar
        }
    }

    private func said(_ list: [WorkMap.Turn], _ m: WorkMap) -> some View {
        ForEach(list) { t in
            if t.mine {
                Text(t.text).font(Theme.callout).foregroundStyle(Theme.onAccent).padding(10)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                    .frame(maxWidth: .infinity, alignment: .trailing).id(t.id)
            } else {
                ReadingText(t.text, t.id == m.turns.last?.id ? .heading : .callout).id(t.id)
            }
        }
    }

    @ViewBuilder private func starter(_ m: WorkMap) -> some View {
        Text(m.kind == .organization ? "I'll ask who works for whom, one question at a time." : "I'll ask how it runs, one question at a time.").font(Theme.heading()).foregroundStyle(Theme.ink)
        Button(m.boxes.isEmpty ? "Start" : "Ask me what's missing") { ask(spoken: false) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(working)
        Text(m.kind == .organization
             ? "Your answers, this map, your teams and people list, and who meets with whom go to the AI, with first names and last initials."
             : "Your answers, this map, your teams and people list, and lines from your meetings and notes about it go to the AI.")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    private var bar: some View {
        HStack(spacing: 8) {
            TextField("Answer, or say what to change", text: $text, axis: .vertical).lineLimit(1...4).submitLabel(.send).returnSends($text) { send(text) }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            TalkButton(voice: voice, terms: { store.people.map(\.name) + store.knowHow.areas.map(\.name) + store.products.map(\.name) }, send: { said in
                if working { queued = [queued, said].compactMap { $0 }.joined(separator: " ") } else { send(said, spoken: true) }
            })
            Button { send(text) } label: {
                Image(systemName: "arrow.up").font(Theme.iconLarge).foregroundStyle(Theme.onAccent).frame(width: 48, height: 48).background(Circle().fill(Theme.accent)).platinumRailCircle()
            }
            .buttonStyle(.plain)
            .disabled(working || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.surface)
    }

    private func notice(_ s: String) { Platform.announce(s); store.keepTurns(id) { $0.turns.append(.init(mine: false, text: s)) } }

    private func send(_ raw: String, spoken: Bool = false) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !working else { return }
        text = ""
        store.keepTurns(id) { $0.turns.append(.init(mine: true, text: q)) }
        ask(spoken: spoken)
    }

    /// Sends the map and what was just said; the reply's changes go on the map as one change with Undo.
    private func ask(spoken: Bool) {
        guard !working, let m = store.map(id) else { return }
        guard let client = ClaudeClient.current(deep: !spoken) else { problem = ClaudeError.noKey.userMessage; return }
        problem = nil
        working = true
        let said = m.turns.last?.mine == true ? m.turns.last?.text ?? "" : ""
        var earlier = m
        if !said.isEmpty { earlier.turns.removeLast() }
        let back = MapPrompt.background(m, meetings: store.keptMeetings, knowHow: store.knowHow, people: store.people)
        let request = MapPrompt.request(earlier, said: said, background: back.text)
        let aloud: Int? = spoken ? voice.startReply() : nil
        Task {
            var words: String?
            do {
                if let r = MapPrompt.parse(try await client.send(request)) { land(r); words = r.words } else { problem = "The reply couldn't be read." }
            } catch { problem = ClaudeClient.message(for: error) }
            if let aloud { voice.finish(aloud, extra: words ?? problem) }
            working = false
            if let q = queued { queued = nil; send(q, spoken: true) }
        }
    }

    private func land(_ r: MapPrompt.Reply) {
        // The map as it is now, not as it was sent: something may have been changed by hand meanwhile.
        guard let now = store.map(id) else { return }
        let next = MapPrompt.apply(r, to: now, people: store.people)
        if next != now { store.saveMap(next, label: r.say.isEmpty ? "Changed \(now.title)" : r.say) }
        store.keepTurns(id) { m in
            if !r.words.isEmpty { m.turns.append(.init(mine: false, text: r.words)) }
            m.choices = r.choices
        }
    }

    private func add(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var m = store.map(id) else { return }
        let last = m.kind == .process ? MapLayout.inOrder(m).last?.id : nil
        let b = WorkMap.Box(id: WorkMap.newID(), title: String(t.prefix(80)))
        m.boxes.append(b)
        if let last { m.link(last, b.id, sure: true) }
        store.saveMap(m, label: "Added \(b.title)")
        editing = b
    }

    private func confirmAll(_ m: WorkMap) {
        var now = m
        for i in now.boxes.indices { now.boxes[i].sure = true }
        for i in now.links.indices { now.links[i].sure = true }
        store.saveMap(now, label: "Confirmed \(m.toConfirm) on \(m.title)")
    }
}

/// Changing one box by hand: everything the talk can do, without the AI.
struct MapBoxSheet: View {
    let mapID: UUID
    let box: WorkMap.Box
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var detail = ""
    @State private var area = ""
    @State private var asks = false
    @State private var before = ""

    var body: some View {
        let m = store.map(mapID)
        let org = m?.kind == .organization
        let others = (m?.boxes ?? []).filter { b in b.id != box.id && !(org && m?.reaches(box.id, b.id) == true) }
        NavigationStack {
            Form {
                Section(org ? "Name" : "What happens") { TextField(org ? "Name" : "Step", text: $title) }
                Section(org ? "Job" : "Details") { TextField("Optional", text: $detail, axis: .vertical) }
                Section("Team") {
                    TextField("Whose work it is", text: $area)
                    if !store.knowHow.areas.isEmpty { Menu("From your teams") { ForEach(store.knowHow.areas) { a in Button(a.name) { area = a.name } } }.frame(minHeight: 44) }
                }
                Section(org ? "Works for" : "Comes after") {
                    Picker(org ? "Works for" : "Comes after", selection: $before) {
                        Text(org ? "Nobody on this map" : "Nothing, it's a start").tag("")
                        ForEach(others) { Text($0.title).tag($0.id) }
                        // More than one step can lead here; choosing another replaces them all.
                        if (m?.before(box.id).count ?? 0) > 1 { Text("\(m?.before(box.id).count ?? 0) steps").tag("*") }
                    }
                    .labelsHidden()
                }
                if !org { Section { Toggle("It's a question that can go two ways", isOn: $asks).tint(Theme.switchOn) } }
                Section { Button(org ? "Take them off the map" : "Remove this step", role: .destructive) { remove() } }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(org ? "Person" : "Step").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(box.sure ? "Save" : "That's right") { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .onAppear {
                title = box.title
                detail = box.detail ?? ""
                area = box.area ?? ""
                asks = box.asks
                let b = m?.before(box.id) ?? []
                before = b.count > 1 ? "*" : b.first?.from ?? ""
            }
        }
    }

    private func save() {
        guard var m = store.map(mapID), let i = m.boxes.firstIndex(where: { $0.id == box.id }) else { dismiss(); return }
        func words(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        m.boxes[i].title = words(title) ?? box.title
        m.boxes[i].detail = words(detail)
        m.boxes[i].area = words(area)
        m.boxes[i].asks = asks
        if before != "*" {
            m.links.removeAll { $0.to == box.id && $0.from != before }
            if !before.isEmpty { m.link(before, box.id, sure: true) }
        }
        m.confirm(box.id)
        store.saveMap(m, label: box.sure ? "Changed \(m.boxes[i].title)" : "Confirmed \(m.boxes[i].title)")
        dismiss()
    }

    private func remove() {
        if var m = store.map(mapID) { m.remove(box.id); store.saveMap(m, label: "Removed \(box.title)") }
        dismiss()
    }
}

// MARK: Drawing

/// The map, shrunk to fit as far as it stays readable, then scrolled. A process on iPhone, and any map at the largest text sizes, is a list.
struct MapDrawing: View {
    let map: WorkMap
    let wide: Bool
    let open: (WorkMap.Box) -> Void
    let move: (_ who: String, _ boss: String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if map.boxes.isEmpty {
            Text(map.kind == .organization ? "Nobody on it yet." : "Nothing drawn yet. It fills in as you answer.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if typeSize.isAccessibilitySize || (map.kind == .process && !wide) {
            ScrollView { MapSteps(map: map, open: open).padding(14) }
        } else {
            GeometryReader { geo in
                let l = MapLayout.build(map)
                let fit = min((geo.size.width - 32) / max(1, l.size.width), (geo.size.height - 32) / max(1, l.size.height))
                let scale = min(1, max(0.72, fit))
                ScrollView([.horizontal, .vertical]) {
                    MapSheet(map: map, layout: l, open: open, move: move)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: l.size.width * scale, height: l.size.height * scale, alignment: .topLeading)
                        .padding(16)
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }
            }
        }
    }
}

/// The drawing itself, at full size: also what's shared as a picture. With no `open`, nothing can be tapped.
struct MapSheet: View {
    let map: WorkMap
    let layout: MapLayout
    var open: ((WorkMap.Box) -> Void)? = nil
    var move: ((String, String) -> Void)? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.rows, id: \.name) { r in
                RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.surfaceRaised.opacity(0.6)).frame(width: layout.size.width, height: r.height).offset(y: r.top)
                Text(r.name).font(Theme.caption.weight(.semibold)).foregroundStyle(r.name == MapLayout.nobody ? Theme.warning : Theme.inkSecondary).lineLimit(3)
                    .frame(width: MapLayout.names - 24, height: r.height, alignment: .leading).offset(x: 12, y: r.top)
            }
            ForEach(map.links) { l in arrow(l) }
            ForEach(map.boxes) { b in
                if let s = layout.spots[b.id] { box(b).frame(width: s.width, height: s.height).offset(x: s.minX, y: s.minY) }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    @ViewBuilder private func box(_ b: WorkMap.Box) -> some View {
        let face = MapFace(box: b, top: map.kind == .organization && map.before(b.id).isEmpty && !map.after(b.id).isEmpty, area: map.kind == .organization)
        if let open {
            let button = Button { open(b) } label: { face }.buttonStyle(.plain).accessibilityLabel(words(b)).accessibilityHint("Opens it to change it")
            if map.kind == .organization, let move {
                button.draggable(b.id).dropDestination(for: String.self) { ids, _ in
                    guard let who = ids.first, map.box(who) != nil, who != b.id else { return false }
                    move(who, b.id)
                    return true
                }
            } else { button }
        } else { face }
    }

    private func words(_ b: WorkMap.Box) -> String {
        let before = map.before(b.id).compactMap { map.box($0.from)?.title }
        let link = before.isEmpty ? nil : (map.kind == .organization ? "works for " : "after ") + NextStep.list(before)
        return [b.title, b.detail, b.area, link, b.sure ? nil : "not confirmed"].compactMap { $0 }.joined(separator: ", ")
    }

    private func arrow(_ l: WorkMap.Link) -> some View {
        let p = layout.route(l, map.kind)
        return ZStack(alignment: .topLeading) {
            Path { path in
                guard let first = p.first else { return }
                path.move(to: first)
                for q in p.dropFirst() { path.addLine(to: q) }
            }
            .stroke(l.sure ? Theme.inkSecondary : Theme.accentText, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round, dash: l.sure ? [] : [6, 4]))
            if map.kind == .process, let end = p.last {
                Path { path in
                    path.move(to: end)
                    path.addLine(to: CGPoint(x: end.x - 9, y: end.y - 5))
                    path.addLine(to: CGPoint(x: end.x - 9, y: end.y + 5))
                    path.closeSubpath()
                }
                .fill(l.sure ? Theme.inkSecondary : Theme.accentText)
            }
            if let t = l.label, !t.isEmpty, let start = p.first, p.count > 1 {
                // Beside where it leaves, on the side it's going, so a check's two ways don't share a spot.
                let down = p.count > 2 && p[2].y > start.y
                Text(t).font(Theme.caption2.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
                    .padding(.horizontal, 3).background(Theme.surface)
                    .offset(x: start.x + 3, y: p.count == 2 ? start.y - 19 : down ? start.y + 7 : start.y - 21)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One box: a person or a step. A check is drawn in its own colour with a question mark; one nobody confirmed is dashed.
struct MapFace: View {
    let box: WorkMap.Box
    var top = false
    /// Shows the area when there are no rows to say it.
    var area = false

    var body: some View {
        VStack(spacing: 2) {
            Text(box.title).font(Theme.callout.weight(.semibold)).foregroundStyle(top ? Theme.onAccent : Theme.ink).lineLimit(2).minimumScaleFactor(0.75)
            if let under = box.detail ?? (area ? box.area : nil) {
                Text(under).font(Theme.caption).foregroundStyle(top ? Theme.onAccent.opacity(0.85) : Theme.inkSecondary).lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(top ? Theme.accent : Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
            .strokeBorder(box.asks ? Theme.warning : box.sure ? Theme.inkFaint : Theme.accentText, style: StrokeStyle(lineWidth: box.sure ? 1.2 : 1.8, dash: box.sure ? [] : [6, 4])))
        .overlay(alignment: .topTrailing) {
            if box.asks { Image(systemName: "questionmark.circle.fill").font(Theme.caption).foregroundStyle(Theme.warning).padding(4).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
    }
}

/// The map from top to bottom, for iPhone and the largest text sizes.
struct MapSteps: View {
    let map: WorkMap
    let open: (WorkMap.Box) -> Void

    var body: some View {
        let steps = MapLayout.inOrder(map)
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, b in
                Button { open(b) } label: {
                    VStack(spacing: 2) {
                        Text(b.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(under(b)).font(Theme.caption).foregroundStyle((b.area ?? "").isEmpty && map.kind == .process ? Theme.warning : Theme.inkSecondary)
                        ForEach(ways(b, next: i + 1 < steps.count ? steps[i + 1].id : nil), id: \.self) { w in Text(w).font(Theme.caption).foregroundStyle(b.asks ? Theme.warning : Theme.inkSecondary) }
                    }
                    .multilineTextAlignment(.center)
                    .padding(10).frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised.opacity(0.5)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .strokeBorder(b.asks ? Theme.warning : b.sure ? Theme.inkFaint : Theme.accentText, style: StrokeStyle(lineWidth: b.sure ? 1.2 : 1.8, dash: b.sure ? [] : [6, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityValue(b.sure ? "" : "Not confirmed")
                .accessibilityHint("Opens it to change it")
                if i + 1 < steps.count {
                    let joined = map.kind == .process && map.after(b.id).contains { $0.to == steps[i + 1].id }
                    Rectangle().fill(joined ? Theme.inkSecondary : Color.clear).frame(width: 2, height: 14).accessibilityHidden(true)
                }
            }
        }
    }

    private func under(_ b: WorkMap.Box) -> String {
        if map.kind == .organization {
            let boss = map.before(b.id).first.flatMap { map.box($0.from)?.title }
            return [b.detail ?? b.area, boss.map { "works for \($0)" }].compactMap { $0 }.joined(separator: ", ")
        }
        return [(b.area ?? "").isEmpty ? "Nobody named yet" : b.area, b.detail].compactMap { $0 }.joined(separator: ". ")
    }

    /// Where it goes, unless that's plainly the next one down.
    private func ways(_ b: WorkMap.Box, next: String?) -> [String] {
        guard map.kind == .process else { return [] }
        return map.after(b.id).compactMap { l in
            guard let t = map.box(l.to)?.title else { return nil }
            if l.to == next, (l.label ?? "").isEmpty { return nil }
            return (l.label.map { "\($0): " } ?? "Then: ") + t
        }
    }
}

// MARK: Sharing

/// The map as a picture, drawn when it's shared.
struct MapPicture: Transferable {
    let map: WorkMap
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { p in try await MapExport.png(p.map) }.suggestedFileName("Map.png")
    }
}

struct MapPDF: Transferable {
    let map: WorkMap
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { p in try await MapExport.pdf(p.map) }.suggestedFileName("Map.pdf")
    }
}

@MainActor
enum MapExport {
    struct Failed: Error {}

    private static func page(_ m: WorkMap) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(m.title).font(Theme.title()).foregroundStyle(Theme.ink)
            MapSheet(map: m, layout: MapLayout.build(m))
            if m.toConfirm > 0 { Text("Dashed: not confirmed yet.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        .padding(28)
        .background(Theme.surface)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    static func png(_ m: WorkMap) throws -> Data {
        let r = ImageRenderer(content: page(m))
        r.scale = 2
        #if os(iOS)
        guard let d = r.uiImage?.pngData() else { throw Failed() }
        return d
        #else
        guard let t = r.nsImage?.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { throw Failed() }
        return d
        #endif
    }

    static func pdf(_ m: WorkMap) throws -> Data {
        let out = NSMutableData()
        var ok = false
        ImageRenderer(content: page(m)).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let to = CGDataConsumer(data: out), let pdf = CGContext(consumer: to, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            ok = true
        }
        guard ok else { throw Failed() }
        return out as Data
    }
}
