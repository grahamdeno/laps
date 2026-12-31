import SwiftUI

// An action, talked through (0.50, drawing 38 approved 2026-12-29).

/// The bar at the bottom of the iPhone answers Jonas while an action is talked through.
@MainActor
final class SheetTalk: ObservableObject {
    static let shared = SheetTalk()
    enum Want: Equatable { case type, listen, said(String) }
    @Published var talking: UUID?
    @Published var want: Want?
}

/// One action: what's known, what's assumed, what's missing, the dates, what done looks like and what Jira should say. On iPad the talk is beside it.
struct SheetPage: View {
    let id: UUID
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var worker = SheetWorker.shared
    @ObservedObject private var bar = SheetTalk.shared
    @Environment(\.dismiss) private var leave
    /// The line being answered.
    @State private var open: UUID?
    @State private var text = ""
    @FocusState private var typing: Bool

    private var talking: Bool { !wide && bar.talking == id }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let a = store.openAction(id) {
                    let s = store.sheet(id)
                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: 18) {
                                VStack(alignment: .leading, spacing: 14) { head(a); if let s { state(s, a); happened; lines(s) } else { waiting(a); happened } }.frame(maxWidth: .infinity, alignment: .topLeading)
                                VStack(alignment: .leading, spacing: 14) { if let s { SheetTalkCard(sheet: s, wide: true); jira(s, a) } }.frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                        } else if talking, let s {
                            SheetTalkCard(sheet: s, wide: false).id("talk")
                        } else {
                            VStack(alignment: .leading, spacing: 14) { head(a); if let s { state(s, a); happened; lines(s); jira(s, a) } else { waiting(a); happened } }
                        }
                    }
                    .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 14)
                } else {
                    Text("This one is done, or its meeting is gone.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(18).onAppear { if bar.talking == id { bar.talking = nil } }
                }
            }
            .onChange(of: store.sheet(id)?.talk.count) { _, _ in if talking { withAnimation { proxy.scrollTo("talk", anchor: .bottom) } } }
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .toolbar { if talking { ToolbarItem(placement: .confirmationAction) { Button("See the page") { bar.talking = nil } } } }
        .task {
            if Demo.screen == "p-sheet-talk", !wide { bar.talking = id }
            if store.sheet(id) == nil, !Demo.isOn, let a = store.openAction(id) { Task { await worker.work([a], store: store) } }
        }
        .onDisappear { if bar.talking == id { bar.talking = nil } }
    }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
    private var happened: some View { HappenedList(id: id) { push(.meeting($0)) }.padding(.horizontal, 4) }
    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private func head(_ a: (item: ActionItem, meeting: Meeting)) -> some View {
        let due = ActionDue.date(from: a.item.due, meetingDate: a.meeting.startedAt)
        let whose = a.item.mine == true ? "Yours" : (a.item.owner ?? "").isEmpty ? "No owner heard yet" : "\(a.item.owner ?? "") has it"
        let on = a.item.projects(in: a.meeting).first
        let line = (due.map { "\(whose), due \(TodayTalk.near($0, Date()))." } ?? "\(whose), no date.") + (on.map { " For \($0)." } ?? "")
        return VStack(alignment: .leading, spacing: 4) { BigTitle(a.item.text); small(line) }
    }

    @ViewBuilder private func waiting(_ a: (item: ActionItem, meeting: Meeting)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let p = worker.problem[id] {
                Text(p).font(Theme.Pic.plain).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await worker.work([a], store: store) } }.buttonStyle(SmallButtonStyle(primary: true))
            } else {
                HStack(spacing: 10) { ProgressView(); Text("Going through what was said about it").font(Theme.Pic.text).foregroundStyle(Theme.ink) }
                small("Your meetings, the project\u{2019}s page and Jira. About a minute the first time.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func state(_ s: TalkSheet, _ a: (item: ActionItem, meeting: Meeting)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("HOW COMPLETE IT IS")
            Text(s.words).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if !wide, let p = worker.problem[id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            FlowButtons {
                if !wide { Button("Talk it through") { bar.talking = id; if s.talk.isEmpty, !Demo.isOn { Task { await worker.talk(s, you: "", store: store) } } }.buttonStyle(SmallButtonStyle(primary: true)) }
                if a.item.mine != true, let o = owner(a.item) { Button("What to ask \(MeetingBrief.first(o))") { push(.askPerson(o)) }.buttonStyle(SmallButtonStyle(primary: wide)) }
                Button("It\u{2019}s done") { store.setAction(meetingID: a.meeting.id, actionID: id, done: true); TubeDrums.play(.done); leave() }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func owner(_ a: ActionItem) -> String? {
        guard let o = a.owner, !o.isEmpty, !Tell.several(o) else { return nil }
        return MeetingFocus.matchPerson(o, people: store.people)?.name ?? o
    }

    // MARK: What's on it

    @ViewBuilder private func lines(_ s: TalkSheet) -> some View {
        if !s.known.isEmpty { card("WHAT WE KNOW") { ForEach(s.known) { k in dot(k.text, k.from) } } }
        if !s.assumed.isEmpty { card("ASSUMING, TO CHECK") { ForEach(Array(s.assumed.enumerated()), id: \.element.id) { n, o in if n > 0 { hair }; assumed(o) } } }
        if !s.missing.isEmpty { card("WHAT WE DON\u{2019}T KNOW") { ForEach(Array(s.missing.enumerated()), id: \.element.id) { n, o in if n > 0 { hair }; missing(o) } } }
        if !s.days.isEmpty {
            card("DATES") {
                ForEach(s.days) { d in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(JiraBook.day(d.date).map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? d.date).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minWidth: 54, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) { Text(d.text).font(Theme.Pic.text).foregroundStyle(Theme.ink); if !d.note.isEmpty { small(d.note) } }
                    }
                    .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
                }
            }
        }
        if !s.doneWhen.isEmpty { card("WHAT DONE LOOKS LIKE") { ForEach(Array(s.doneWhen.enumerated()), id: \.offset) { _, t in dot(t, "") } } }
    }

    private func card<V: View>(_ title: String, @ViewBuilder _ inside: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 10) { PicLabel(title); inside() }.frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func dot(_ t: String, _ under: String, warn: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Circle().fill(warn ? Theme.warning : Theme.link).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) { Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink); if !under.isEmpty { small(under) } }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func assumed(_ o: TalkSheet.Open) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            dot(o.text, under(o), warn: true)
            if open == o.id { answerBox(o, "What\u{2019}s right?") } else {
                FlowButtons {
                    Button("That\u{2019}s right") { store.answerSheet(id, o, "", line: o.text, from: "You, \(ShelfView.day(Date()))") }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    Button("It\u{2019}s wrong") { begin(o) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    ask(o)
                }
            }
        }
    }

    private func missing(_ o: TalkSheet.Open) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            dot(o.text, under(o), warn: true)
            if open == o.id { answerBox(o, "The answer") } else {
                FlowButtons {
                    Button("I know it") { begin(o) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    ask(o)
                    Button("Not needed") { store.notNeeded(id, o) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                }
            }
        }
    }

    @ViewBuilder private func ask(_ o: TalkSheet.Open) -> some View {
        if !o.who.isEmpty, !store.isMe(o.who) { Button("Ask \(MeetingBrief.first(o.who))") { push(.askPerson(o.who)) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
    }

    /// "Marcus would know. You see him at 2:00."
    private func under(_ o: TalkSheet.Open) -> String {
        var out = o.why.isEmpty ? [] : [MeetingBrief.ended(o.why)]
        if let a = o.askedAt { out.append("Asked \(MeetingBrief.first(o.who)) \(ShelfView.day(a)).") } else if !o.who.isEmpty, !store.isMe(o.who) {
            let first = MeetingBrief.first(o.who)
            if let m = store.nextWith(o.who) { out.append("\(first) would know. You see \(first) \(TodayTalk.near(m.start, Date())) at \(m.start.clock).") } else { out.append("\(first) would know.") }
        }
        return out.joined(separator: " ")
    }

    private func begin(_ o: TalkSheet.Open) { text = ""; open = o.id; Task { try? await Task.sleep(nanoseconds: 80_000_000); typing = true } }

    private func answerBox(_ o: TalkSheet.Open, _ prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(prompt, text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).returnSends($text) { save(o) }.padding(.horizontal, 15).padding(.vertical, 12)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            FlowButtons {
                Button("Save") { save(o) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") { open = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
        }
    }
    private func save(_ o: TalkSheet.Open) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.answerSheet(id, o, t, line: o.assumed ? t : "\(o.text) \(t)", from: "You, \(ShelfView.day(Date()))")
        open = nil
    }

    @ViewBuilder private func jira(_ s: TalkSheet, _ a: (item: ActionItem, meeting: Meeting)) -> some View {
        let edits = s.edits.filter { store.jira.item($0.key) != nil }
        if !edits.isEmpty {
            card("IN JIRA, NOW AND NEW") {
                NowNewList(edits: edits)
                FlowButtons { Button("Add to my Jira list") { store.sheetInJira(s, edits) }.buttonStyle(SmallButtonStyle(primary: false)).disabled(!store.jiraChangeable) }
                small("Nothing changes in Jira until you load it.")
            }
        }
    }
}

/// The conversation about it, and what it just added.
struct SheetTalkCard: View {
    let sheet: TalkSheet
    let wide: Bool
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var worker = SheetWorker.shared
    @ObservedObject private var bar = SheetTalk.shared
    @StateObject private var voice = VoiceTalk()
    @State private var text = ""
    @State private var all = false
    @State private var writing = false
    /// What was just said, until Jonas has answered it.
    @State private var said = ""
    @FocusState private var typing: Bool

    private var busy: Bool { worker.working.contains(sheet.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                PicLabel("TALK IT THROUGH")
                if sheet.talk.count > 2 { Button(all ? "Only the latest" : "Earlier") { all.toggle() }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
                ForEach(all ? sheet.talk : Array(sheet.talk.suffix(2))) { t in turn(t, last: t.id == sheet.talk.last?.id) }
                if busy {
                    if !said.isEmpty { QuestionBubble(text: said) }
                    HStack(spacing: 10) { ProgressView(); Text("Thinking about it").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44)
                } else if sheet.talk.isEmpty {
                    Text("Jonas asks, you answer, and the page fills in.").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    Button("Start") { send("", spoken: false) }.buttonStyle(SmallButtonStyle(primary: true))
                }
                if let p = worker.problem[sheet.id], !busy {
                    Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                    if !said.isEmpty { Button("Try again") { send(said, spoken: false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                }
                VoiceStatus(voice: voice, onStage: busy)
                if wide || writing || voice.isHearing { field }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            if !busy, let l = sheet.talk.last, !l.added.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    PicLabel("JUST ADDED")
                    ForEach(Array(l.added.enumerated()), id: \.offset) { _, a in
                        HStack(alignment: .firstTextBaseline, spacing: 11) {
                            Circle().fill(Theme.link).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityHidden(true)
                            Text(a).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if let u = worker.undos[sheet.id], UndoCenter.shared.recent.contains(where: { $0.id == u }) {
                        Button("Undo") { UndoCenter.shared.undo(u) }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            }
        }
        .onChange(of: bar.want) { _, w in
            guard let w else { return }
            bar.want = nil
            switch w {
            case .type: writing = true; Task { try? await Task.sleep(nanoseconds: 80_000_000); typing = true }
            case .listen:
                // The second tap sends.
                Task { if voice.isHearing { if let t = await voice.end() { send(t, spoken: true) } } else { await voice.begin(terms: terms()); voice.latch() } }
            case .said(let t): send(t, spoken: true)
            }
        }
        .onDisappear { voice.cancel() }
    }

    @ViewBuilder private func turn(_ t: TalkSheet.Said, last: Bool) -> some View {
        if !t.you.isEmpty { QuestionBubble(text: t.you) }
        (Text(t.jonas).font(Theme.Pic.plain) + Text(t.ask.isEmpty ? "" : (t.jonas.isEmpty ? "" : " ") + t.ask).font(Theme.Pic.button)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        if last, !busy {
            if t.ask.isEmpty { Button("What\u{2019}s still missing?") { send("What\u{2019}s still missing?", spoken: false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) } else {
                FlowButtons {
                    ForEach(t.answers, id: \.self) { a in Button(a) { send(a, spoken: false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                    if !t.answers.contains(where: { $0.lowercased().contains("know") }) { Button("I don\u{2019}t know") { send("I don\u{2019}t know", spoken: false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                }
            }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("Say or type your answer", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).submitLabel(.send).returnSends($text) { send(text, spoken: false) }
                .padding(.horizontal, 15).padding(.vertical, 12).overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            TalkButton(voice: voice, terms: terms, send: { send($0, spoken: true) })
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button("Send") { send(text, spoken: false) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).disabled(busy) }
        }
    }

    private func terms() -> [String] { store.projects.map(\.name) + store.people.map(\.name) + store.glossary.map(\.term) }

    private func send(_ raw: String, spoken: Bool) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Demo.isOn else { return }
        // Still thinking about the last thing: this waits in the field.
        guard !busy else { if !t.isEmpty { text = t; writing = true }; return }
        said = t; text = ""; writing = false; typing = false
        let aloud = spoken ? voice.startReply() : nil, before = sheet.talk.count, id = sheet.id
        Task {
            await worker.talk(store.sheet(id) ?? sheet, you: t, store: store)
            let now = store.sheet(id)?.talk ?? []
            // An answer that didn't work stays, to try again.
            if now.count > before || worker.problem[id] == nil { said = "" }
            if let aloud {
                let l = now.count > before ? now.last : nil
                voice.finish(aloud, extra: l.map { [$0.jonas, $0.ask].filter { !$0.isEmpty }.joined(separator: " ") } ?? worker.problem[id])
            }
        }
    }
}

/// Everything only one person can say, across all their actions and yours.
struct AskPersonPage: View {
    let name: String
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var worker = SheetWorker.shared
    @State private var open: UUID?
    @State private var text = ""
    /// Actions changed by what they said, here.
    @State private var changed: [UUID] = []
    @FocusState private var typing: Bool

    private var first: String { MeetingBrief.first(name) }

    var body: some View {
        let list = store.toAsk(name), said = store.answers(from: name), left = store.unworked(name)
        let busy = left.contains { worker.working.contains($0.item.id) }
        ScrollView {
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 14) { asks(list, left, busy) }.frame(maxWidth: .infinity, alignment: .topLeading)
                        if !said.isEmpty || !changed.isEmpty { VStack(alignment: .leading, spacing: 14) { answers(said) }.frame(maxWidth: .infinity, alignment: .topLeading) }
                    }
                } else { VStack(alignment: .leading, spacing: 14) { answers(said); asks(list, left, busy) } }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 14)
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .task { if !left.isEmpty, !Demo.isOn { Task { await worker.work(left, store: store) } } }
    }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    @ViewBuilder private func asks(_ list: [(sheet: TalkSheet, open: [TalkSheet.Open])], _ left: [(item: ActionItem, meeting: Meeting)], _ busy: Bool) -> some View {
        let n = list.reduce(0) { $0 + $1.open.count }
        VStack(alignment: .leading, spacing: 4) {
            BigTitle("Ask \(first)")
            if n > 0 { small("\(n) \(n == 1 ? "answer" : "answers") only \(first) has.") }
        }
        if n > 0 { how(list, n) }
        if busy {
            HStack(spacing: 10) { ProgressView(); Text("Going through what \(first) has").font(Theme.Pic.text).foregroundStyle(Theme.ink) }.frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else if !left.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Not gone through yet: \(left.count) of \(first)\u{2019}s actions").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if let p = left.compactMap({ worker.problem[$0.item.id] }).first { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                Button("Go through them") { Task { await worker.work(left, store: store) } }.buttonStyle(SmallButtonStyle(primary: n == 0))
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else if n == 0 {
            Text("Nothing to ask \(first) right now.").font(Theme.Pic.plain).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
        ForEach(list, id: \.sheet.id) { x in one(x.sheet, x.open) }
    }

    private func how(_ list: [(sheet: TalkSheet, open: [TalkSheet.Open])], _ n: Int) -> some View {
        let m = store.nextWith(name), set = m.map { m in list.allSatisfy { $0.open.allSatisfy { $0.askIn == MeetingBrief.id(m.title, m.start) } } } ?? false
        return VStack(alignment: .leading, spacing: 10) {
            Text(when(m) ?? "No meeting with \(first) in the next week.").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                if let m {
                    if set { Label("On your list for it", systemImage: "checkmark").font(Theme.Pic.subStrong).foregroundStyle(Theme.live).frame(minHeight: 44) }
                    else { Button("Ask them there") { store.askThere(list, at: m); TubeDrums.play(.right) }.buttonStyle(SmallButtonStyle(primary: true)) }
                }
                Button("Write to \(first)") { write(list) }.buttonStyle(SmallButtonStyle(primary: m == nil))
            }
            small(set ? "They\u{2019}re in that meeting\u{2019}s brief. Afterwards Jonas looks for the answers." : n == 1 ? "One message, in your words." : n == 2 ? "One message with both, in your words." : "One message with all \(n), in your words.")
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func when(_ m: UpcomingMeeting?) -> String? {
        guard let m else { return nil }
        let day = TodayTalk.near(m.start, Date())
        return "You see \(first) \(day) at \(m.start.clock), in \(m.title)."
    }

    /// "FOR YOURS", "FOR RAVI'S".
    private func whose(_ a: ActionItem?) -> String {
        if a?.mine == true { return "FOR YOURS" }
        guard let o = a?.owner, !o.isEmpty else { return "NOBODY HAS THIS ONE" }
        return "FOR \(MeetingBrief.first(o).uppercased())\u{2019}S"
    }
    private func under(_ o: TalkSheet.Open) -> String {
        var out: [String] = []
        if o.assumed { out.append("Assumed for now.") }
        if !o.why.isEmpty { out.append(MeetingBrief.ended(o.why)) }
        if let d = o.askedAt { out.append("Asked \(ShelfView.day(d)).") }
        return out.joined(separator: " ")
    }

    private func write(_ list: [(sheet: TalkSheet, open: [TalkSheet.Open])]) {
        let all = list.flatMap(\.open).map { o in o.assumed ? "Is this right: \(Tell.lower(o.text))?" : o.text }, keep = store
        let words = all.count == 1 ? "\(first), \(Tell.lower(all[0]))" : "\(first), \(all.count) quick questions:\n" + all.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        var t = Tell(who: name, project: list.first?.sheet.project ?? "", words: words, subject: all.count == 1 ? "A question" : "\(all.count) questions")
        t.done = { keep.askedThem(list) }
        UndoCenter.shared.telling = t
    }

    private func one(_ s: TalkSheet, _ list: [TalkSheet.Open]) -> some View {
        let a = store.openAction(s.id), due = a.flatMap { ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt) }
        return VStack(alignment: .leading, spacing: 10) {
            Button { push(.sheet(s.id)) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        PicLabel(whose(a?.item))
                        Text(s.title + (due.map { ", due \(TodayTalk.near($0, Date()))" } ?? "")).font(Theme.Pic.sub).foregroundStyle(Theme.link)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Opens what we know about it")
            ForEach(list) { o in
                hair
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(o.text).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        if !under(o).isEmpty { small(under(o)) }
                    }
                    if open == o.id {
                        TextField("What \(first) said", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).returnSends($text) { save(s, o) }.padding(.horizontal, 15).padding(.vertical, 12)
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                        FlowButtons {
                            Button("Save") { save(s, o) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button("Cancel") { open = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        }
                    } else {
                        FlowButtons {
                            Button("I have the answer") { text = ""; open = o.id; Task { try? await Task.sleep(nanoseconds: 80_000_000); typing = true } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                            Button("Not needed") { store.notNeeded(s.id, o) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func save(_ s: TalkSheet, _ o: TalkSheet.Open) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.answerSheet(s.id, o, t, line: o.assumed ? t : "\(o.text) \(t)", from: "\(name), \(ShelfView.day(Date()))")
        open = nil
        took([s.id], "\(name) answered \u{201C}\(o.text)\u{201D}: \(t)")
    }

    /// Their answer is worked into the page, a moment after the last one.
    private func took(_ ids: [UUID], _ words: String) {
        for i in ids where !changed.contains(i) { changed.append(i) }
        worker.weave(ids, words, store: store)
        if !ids.isEmpty, let last = UndoCenter.shared.recent.first?.id { let w = worker; UndoCenter.shared.whenUndone(last) { w.unweave(ids, words) } }
    }

    // MARK: What they said

    @ViewBuilder private func answers(_ list: [HeardAnswer]) -> some View {
        let got = list.filter(\.answered), still = list.filter { !$0.answered }
        if !list.isEmpty {
            if wide { Text("After \(list[0].meetingTitle)").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) } else { BigTitle("What \(first) said") }
        }
        if !got.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PicLabel("\(first.uppercased()) ANSWERED \(got.count) OF \(list.count)")
                ForEach(Array(got.enumerated()), id: \.element.id) { n, a in
                    if n > 0 { hair }
                    Text(a.answer).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    small((a.quote.isEmpty ? "" : "\u{201C}\(a.quote)\u{201D} ") + "\(a.meetingTitle), \(a.at.clock)")
                    FlowButtons {
                        Button("That\u{2019}s right") { let ids = store.sheets(waitingFor: a); store.keepAnswer(a); took(ids, "\(name) answered \u{201C}\(a.question)\u{201D} in \(a.meetingTitle): \(a.answer)") }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                        Button("Not that") { store.dropAnswer(a) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        Button("What was said") { push(.meeting(a.meetingID)) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
        let sheets = changed.compactMap { store.sheet($0) }
        if !sheets.isEmpty || !still.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PicLabel(sheets.isEmpty ? "STILL OPEN" : "WHAT THAT CHANGES")
                ForEach(sheets) { s in
                    Button { push(.sheet(s.id)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            if worker.working.contains(s.id) { Text("Working it into \u{201C}\(s.title)\u{201D}").font(Theme.Pic.text).foregroundStyle(Theme.ink) } else {
                                Text((worker.wove.contains(s.id) ? s.talk.last?.added.first : nil) ?? s.known.last?.text ?? s.words).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            }
                            if let p = worker.problem[s.id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
                            small("In \u{201C}\(s.title)\u{201D}: \(s.words)")
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                ForEach(still) { a in
                    let next = store.nextWith(name)
                    Text("Still open: \(Tell.lower(a.question))").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if let w = when(next) { small(w) }
                    FlowButtons {
                        if let next { Button("Ask then") { store.askLater(a, at: next) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                        Button("Write to \(first)") { let keep = store; var t = Tell.question(a.question, who: name, project: a.project.isEmpty ? nil : a.project); t.done = { keep.dropAnswer(a) }; UndoCenter.shared.telling = t }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        Button("Drop it") { store.dropAnswer(a) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }
}
