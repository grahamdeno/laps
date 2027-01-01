import SwiftUI

/// What people go by, all in one place (0.78, drawing 98, approved 2027-01-01). A pasted list is checked here first: nothing is kept until "That's right", and one Undo takes it all back.
struct GoesByPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @State private var draft: [GoesBy.Line] = []
    @State private var open: GoesBy.Line?
    @State private var nothing = false

    private var ready: [GoesBy.Line] { draft.filter { !$0.goesBy.isEmpty } }
    private var unknown: [GoesBy.Line] { draft.filter(\.goesBy.isEmpty) }

    var body: some View {
        let waiting = Set(draft.map(\.id))
        let now = store.people.filter { ($0.called ?? "") != "" && !waiting.contains(PersonName.key($0.name)) }
        let known = Set(now.map { PersonName.key($0.name) })
        let rest = store.peopleBook().list().filter { $0.name.contains(" ") && !waiting.contains($0.id) && !known.contains($0.id) }
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BigTitle("What people go by", wide: wide)
                    Text("What Jonas shows, writes and says. Full names stay on each person\u{2019}s page and match their invites.")
                        .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    paste
                    if !ready.isEmpty {
                        part("Check these", ready, button: "Change")
                        Button("That\u{2019}s right") { keep() }.buttonStyle(PrimaryButtonStyle())
                            .accessibilityHint("Keeps what \(ready.count == 1 ? "1 person goes" : "\(ready.count) people go") by. Undo puts it back.")
                    }
                    if !unknown.isEmpty { part("I don\u{2019}t know yet", unknown, button: "Say it") }
                    if !now.isEmpty { part("They go by", now.map { GoesBy.Line(name: $0.name, goesBy: $0.called ?? "", also: $0.also ?? []) }, button: "Change") }
                    if !rest.isEmpty { part("First name and last initial", rest.map { e in GoesBy.Line(name: e.name, goesBy: "", also: store.entryShown(e)) }, button: "Change") }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            if wide, let o = open {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                ScrollView { GoesByEditor(line: o, done: put, cancel: { open = nil }).id(o.id).padding(20) }.frame(width: 360)
            }
        }
        .screenBackground()
        .inlineTitle()
        .onAppear { if Demo.screen == "p-goesby", draft.isEmpty { draft = GoesBy.read(Demo.goesByList) } }
        .sheet(item: Binding(get: { wide ? nil : open }, set: { open = $0 })) { o in
            ScrollView { GoesByEditor(line: o, done: put, cancel: { open = nil }).padding(20) }.screenBackground().environmentObject(store).sheetStyle()
        }
    }

    private var paste: some View {
        DeskCard {
            Text("Paste a list, one person on each line: full name = what they go by.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Button {
                let got = GoesBy.read(Platform.pasteboardString ?? "")
                nothing = got.isEmpty
                draft = draft.filter { d in !got.contains { $0.id == d.id } } + got
            } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                .buttonStyle(SmallButtonStyle(primary: draft.isEmpty))
            if nothing { Text("No names in what you copied. A line looks like \u{201C}Dana Reyes = Dana R.\u{201D}").font(Theme.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func part(_ title: String, _ lines: [GoesBy.Line], button: String) -> some View {
        DeskCard(title: title.uppercased()) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                let shown = l.goesBy.isEmpty ? TeamName.plain(l.name) : l.goesBy
                PicRow(title: shown, detail: shown == l.name ? "" : l.name, first: i == 0, mark: { PicFace(name: l.name).accessibilityHidden(true) }, end: {
                    Button(button) { open = l }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("\(button): \(l.name)")
                })
            }
        }
    }

    private func put(_ l: GoesBy.Line) {
        open = nil
        if let i = draft.firstIndex(where: { $0.id == l.id }) { draft[i] = l; return }
        // Changed here, one at a time: kept at once, like the Edit page.
        store.changeGoesBy(l)
    }

    private func keep() {
        store.keepGoesBy(ready)
        draft = unknown
    }
}

/// One person's two fields.
struct GoesByEditor: View {
    let line: GoesBy.Line
    let done: (GoesBy.Line) -> Void
    let cancel: () -> Void
    @State private var goesBy: String
    @State private var also: String

    init(line: GoesBy.Line, done: @escaping (GoesBy.Line) -> Void, cancel: @escaping () -> Void) {
        self.line = line; self.done = done; self.cancel = cancel
        _goesBy = State(initialValue: line.goesBy)
        _also = State(initialValue: line.also.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(line.name).font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            GoesByFields(name: line.name, goesBy: $goesBy, also: $also)
            HStack(spacing: 10) {
                Button("Cancel") { cancel() }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Save") {
                    done(.init(name: line.name, goesBy: goesBy.trimmingCharacters(in: .whitespacesAndNewlines), also: GoesBy.parts(also)))
                }.buttonStyle(SmallButtonStyle(primary: true))
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}

/// "Goes by" and "Also called", the same here and on the Edit page.
struct GoesByFields: View {
    let name: String
    @Binding var goesBy: String
    @Binding var also: String
    @EnvironmentObject private var store: MeetingStore

    /// Somebody else who goes by this already.
    private var taken: String? {
        let c = goesBy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), me = PersonName.key(name)
        return c.isEmpty ? nil : store.people.first { PersonName.key($0.name) != me && ($0.called?.lowercased() == c || $0.name.lowercased() == c) }?.name
    }

    var body: some View {
        let short = TeamName.plain(name)
        VStack(alignment: .leading, spacing: 6) {
            label("Goes by")
            PersonField(short, text: $goesBy).accessibilityLabel("Goes by")
            hint("What Jonas shows, writes and says, and what the AI sees. Left empty, it\u{2019}s \(short)")
            if let taken { Text("\(taken) goes by that too, so Jonas couldn\u{2019}t tell them apart.").font(Theme.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            label("Also called").padding(.top, 6)
            PersonField("Other names, with commas", text: $also).accessibilityLabel("Also called")
            hint("Other ways people say it, so Jonas knows it\u{2019}s the same person.")
        }
    }
    private func label(_ s: String) -> some View { Text(s).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
    private func hint(_ s: String) -> some View { Text(s).font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
}
