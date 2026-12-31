import SwiftUI

// The day as a story (0.75, drawing 86, approved 2026-12-31). One page: tap a sentence for where it came from, a name for that person's day.

/// What was tapped: beside the story on iPad and Mac, a page of its own on iPhone.
@MainActor
final class StoryOpen: ObservableObject {
    static let shared = StoryOpen()
    enum Item: Identifiable, Equatable {
        case line(UUID), person(String)
        var id: String { switch self { case .line(let i): return i.uuidString; case .person(let n): return "p-" + n } }
    }
    @Published var item: Item?
}

struct StoryView: View {
    let story: DayStory
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var opened = StoryOpen.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { ForEach(story.parts) { part($0) } }
        .environment(\.openURL, OpenURLAction { url in
            if case .person(let n)? = NameLinks.to(url) { MainActor.assumeIsolated { open(.person(n)) }; return .handled }
            guard url.scheme == "jonas-story", let id = url.host.flatMap(UUID.init(uuidString:)) else { return .systemAction }
            MainActor.assumeIsolated { open(.line(id)) }
            return .handled
        })
        .sheet(item: Binding(get: { wide ? nil : opened.item }, set: { if $0 == nil { opened.item = nil } })) { i in
            ScrollView { StorySide(item: i, story: story).padding(20).frame(maxWidth: .infinity, alignment: .leading) }.environmentObject(store).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).sheetStyle()
        }
        .onDisappear { opened.item = nil }
    }

    private func open(_ i: StoryOpen.Item) { withAnimation(.easeOut(duration: 0.2)) { opened.item = opened.item == i && wide ? nil : i } }

    private func part(_ p: DayStory.Part) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 8)
            Text(p.project).font(Theme.Pic.label).textCase(.uppercase).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(words([p.lead])).font(Theme.Pic.say)
            ForEach(Array(p.paragraphs.enumerated()), id: \.offset) { _, g in Text(words(g)).font(Theme.Pic.answer) }
            if let w = p.watch {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Pic(.warn, 16, color: Theme.warning)
                    Text(watch(w)).font(Theme.Pic.answer)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 18)
    }

    private func watch(_ w: DayStory.Line) -> AttributedString {
        var a = AttributedString("Watch: ")
        a.inlinePresentationIntent = .stronglyEmphasized
        return a + words([w])
    }

    /// Each sentence leads to where it came from, each name to the person.
    private func words(_ lines: [DayStory.Line]) -> AttributedString {
        var out = AttributedString()
        for (n, l) in lines.enumerated() {
            var s = store.named(l.text)
            let said = store.toYou(l.text)
            for r in NameMarks.ranges(said, store.namePattern) {
                guard let who = NameLinks.person(String(said[r]), store.nameBook), let u = NameLinks.url(.person(who)) else { continue }
                let a = s.index(s.startIndex, offsetByCharacters: said.distance(from: said.startIndex, to: r.lowerBound)), b = s.index(a, offsetByCharacters: said.distance(from: r.lowerBound, to: r.upperBound))
                s[a..<b].link = u; s[a..<b].foregroundColor = Theme.link
            }
            let to = URL(string: "jonas-story://\(l.id.uuidString)")
            for r in s.runs.map({ ($0.range, $0.link) }) where r.1 == nil { s[r.0].link = to; s[r.0].foregroundColor = Theme.ink }
            if opened.item == .line(l.id) { s.backgroundColor = Theme.selected }
            out += (n == 0 ? AttributedString() : AttributedString(" ")) + s
        }
        return out
    }
}

/// Where a sentence came from, or someone's day.
struct StorySide: View {
    let item: StoryOpen.Item
    let story: DayStory
    @EnvironmentObject private var store: MeetingStore
    @State private var fixing = false
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        switch item {
        case .line(let id): if let l = story.line(id) { source(l).id(id) }
        case .person(let n): person(n).id(n)
        }
    }

    private func source(_ l: DayStory.Line) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            PicLabel("WHERE THIS CAME FROM")
            Text(store.toYou(l.text)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            ForEach(Array(l.sources.prefix(6).enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.said).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                    if let m = s.meeting, store.meeting(m) != nil { WordButton(s.from) { StoryOpen.shared.item = nil; AskAnywhere.shared.go = .meeting(m) } }
                    else { Text(s.from).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(Theme.name).frame(width: 3) }
            }
            if fixing {
                Text("What should it say?").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                TextField("In your words", text: $words, axis: .vertical).textFieldStyle(.plain).focused($typing).lineLimit(2...6).padding(14)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                FlowButtons {
                    Button("Save that") { store.correctStory(l.id, words); fixing = false }.buttonStyle(SmallButtonStyle(primary: true)).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !story.parts.contains(where: { $0.lead.id == l.id }) { Button("Just take it out") { store.correctStory(l.id, ""); StoryOpen.shared.item = nil }.buttonStyle(SmallButtonStyle(primary: false)) }
                }
            } else { Button("Not quite") { words = l.text; fixing = true; typing = true }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Say what it should say") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func person(_ name: String) -> some View {
        let day = store.storyOf(name, in: story), first = MeetingBrief.first(name)
        let team = store.knowHow.area(of: name).first?.name ?? store.people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? ""
        let owed = store.followedRows.filter { r in r.item.mine == true && r.input.waitingOn.map(KnowHow.plain) == KnowHow.plain(name) }
        let say = day.flatMap { $0.lines.map(\.text) }.joined(separator: " ")
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if !team.isEmpty { Text(team).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            ForEach(day, id: \.project) { d in
                VStack(alignment: .leading, spacing: 4) {
                    PicLabel(d.project.uppercased())
                    ForEach(d.lines) { l in Text(store.toYou(l.text)).font(Theme.Pic.answer).foregroundStyle(Theme.ink).textSelection(.enabled) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Text(owed.isEmpty ? "\(first) isn\u{2019}t waiting on you." : "\(first) is waiting on you for: \(MeetingBrief.ended(owed.prefix(2).map { Tell.lower($0.item.text) }.joined(separator: "; ")))").font(Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                if !say.isEmpty { Button("Copy it") { Platform.pasteboardString = say; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("What the story says about \(first), for a stand-up") }
                Button("\(first)\u{2019}s page") { StoryOpen.shared.item = nil; AskAnywhere.shared.go = .person(name) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// On iPad and Mac, in the page's right side.
struct StoryBeside: View {
    let item: StoryOpen.Item
    let story: DayStory
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Spacer(); Button("Close") { withAnimation(.easeOut(duration: 0.2)) { StoryOpen.shared.item = nil } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
            StorySide(item: item, story: story)
        }
    }
}

/// Written when the evening's page opens, and again after a later meeting.
struct StoryState: View {
    let now: Date
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = StoryWriter.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if writer.writing { HStack(spacing: 9) { ProgressView().tint(Theme.accentText); Text("Writing up your day").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.accessibilityElement(children: .combine) }
            else {
                if let p = writer.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                if ClaudeClient.current() != nil || Demo.isOn { WordButton(store.story(now) == nil ? "Write up my day" : "Write it again", quiet: true) { Task { await writer.write(store) } } }
            }
        }
        .task(id: store.keptMeetings.first?.id) { await writer.writeIfDue(store) }
    }
}
