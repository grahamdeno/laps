import SwiftUI

/// The top of a page (0.84): where it stands, the one line that was said, the next move. In the same order on every kind of page.
struct PageMoveView: View {
    let move: PageMove
    /// Opens everything the page knows, to read and to change.
    var details: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var call = JonasCall.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if let s = move.standing { standing(s) }
                if !move.head.isEmpty { Text(store.named(move.head)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
                if !move.stand.isEmpty { Text(store.named(move.stand)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            }
            if let s = move.said { said(s) }
            ForEach(move.shown) { part($0) }
            if !move.draft.isEmpty { DraftWords(words: move.draft) }
            if let m = move.main { WideButton(m.title, m.go) }
            if !move.ask.isEmpty { Text(store.named(move.ask)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
            if !move.answers.isEmpty { FlowButtons { ForEach(move.answers) { a in Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false)) } } }
            if !move.small.isEmpty { FlowButtons { ForEach(move.small) { a in Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false)) } } }
            ForEach(move.shownAfter) { part($0) }
            if let details { ShowDetails(go: details) }
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    private func standing(_ s: PageMove.Standing) -> some View {
        HStack(spacing: 7) {
            Image(systemName: s.level == .warn ? "triangle.fill" : s.level == .fine ? "circle.fill" : "questionmark").font(Theme.caption).accessibilityHidden(true)
            Text(s.words).font(Theme.Pic.subStrong)
        }
        .foregroundStyle(s.level == .warn ? Theme.warning : Theme.ink)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func said(_ s: PageMove.Said) -> some View {
        let words = HStack(spacing: 12) {
            Rectangle().fill(Theme.link).frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text("\u{201C}\(s.words)\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                if !s.by.isEmpty { Text(s.by).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if s.open != nil { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }
        }
        .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
        if let go = s.open { Button(action: go) { words }.buttonStyle(.plain).accessibilityHint("Opens what was said") } else { words }
    }

    private func part(_ p: PageMove.Part) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(p.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).padding(.bottom, 7).accessibilityAddTraits(.isHeader)
            ForEach(p.lines) { l in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                line(l)
            }
        }
        .padding(.top, 4)
    }

    private func lit(_ l: PageMove.Line) -> Bool { call.on && call.lit.map { l.id.contains($0) } == true }

    @ViewBuilder private func line(_ l: PageMove.Line) -> some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            (Text(l.title) + (l.was.isEmpty ? Text("") : Text(" ") + Text(l.was).strikethrough().foregroundColor(Theme.inkSecondary)) + (l.now.isEmpty ? Text("") : Text(" ") + Text(l.now).bold()))
                .font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            if !l.detail.isEmpty { Text(store.named(l.detail)).font(Theme.Pic.sub).foregroundStyle(l.warn ? Theme.warning : Theme.inkSecondary).multilineTextAlignment(.leading) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 10) {
            if let go = l.open {
                Button(action: go) {
                    HStack(spacing: 10) { words; if l.act == nil { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) } }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else { words }
            if let a = l.act { Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("\(a.title): \(l.title)") }
        }
        .frame(minHeight: 48).padding(.vertical, 4)
        // What a call just changed.
        .padding(.horizontal, lit(l) ? 10 : 0)
        .background { if lit(l) { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.warning, lineWidth: 2) } }
        .id(lit(l) ? ShowsWhatChanged.line : l.id)
    }
}

/// On a call, the line that was just changed comes into view, above his words.
struct ShowsWhatChanged: ViewModifier {
    static let line = "whatChanged"
    let proxy: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.onReceive(JonasCall.shared.$lit) { l in if l != nil { Task { await show() } } }
    }
    private func show() async {
        guard JonasCall.shared.on else { return }
        // Once it's drawn, and its page has come in.
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard JonasCall.shared.lit != nil else { return }
        withAnimation(still ? nil : .easeOut(duration: 0.3)) { proxy.scrollTo(Self.line, anchor: UnitPoint(x: 0.5, y: 0.25)) }
    }
}

/// The last line on every page (drawing 121).
struct ShowDetails: View {
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack { Text("Show details").font(Theme.Pic.button); Spacer(); Image(systemName: "chevron.right").font(Theme.icon).accessibilityHidden(true) }.frame(minHeight: 50)
            }
            .foregroundStyle(Theme.link).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 10).accessibilityHint("Everything about this, to read and to change")
        #if os(macOS)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { MacPics.spot = $0 }
        #endif
    }
}

private struct ShowsDetailsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The page was opened by Show details: everything, as it was before the next move came first.
    var showsDetails: Bool { get { self[ShowsDetailsKey.self] } set { self[ShowsDetailsKey.self] = newValue } }
}

/// The top of one thing's page, with the sheets its buttons open.
struct ThingMove: View {
    let thing: ThingRef
    @EnvironmentObject private var store: MeetingStore
    @State private var pick: MovePick?

    var body: some View {
        Group {
            if let m = store.move(for: thing, pick: { pick = $0 }) {
                PageMoveView(move: m, details: { AskAnywhere.shared.go = .details(.thing(thing.kind, thing.id)) })
            } else { Text("This isn\u{2019}t kept any more.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary) }
        }
        .sheet(item: $pick) { p in MoveSheet(pick: p).environmentObject(store).sheetStyle() }
    }
}

/// Who has it, the day, the answer, or what was said.
private struct MoveSheet: View {
    let pick: MovePick
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch pick {
        case .who(let r): who(r)
        case .date(let r):
            MilestoneDateSheet(ask: DateAsk(id: UUID(uuidString: r.id) ?? UUID(), title: store.thingName(r)?.title ?? "", date: store.knownDate(r)?.day ?? Date().addingTimeInterval(7 * 86_400)), project: store.thingName(r)?.project ?? "")
        case .answer(let r): if let q = store.question(r) { AnswerSheet(question: q.text, project: q.project.name) }
        case .heard(let r):
            if let a = store.action(r) { ActionSaidSheet(item: a.action, meeting: a.meeting) { dismiss(); AskAnywhere.shared.go = .meeting(a.meeting.id) } }
            else if let l = store.line(r) { HeardContextSheet(item: l.item, project: l.project.name) }
        case .someone(let q, let p):
            WhoSheet(title: "Who would know?") { n in
                var t = Tell.question(q, who: n, project: p)
                t.done = { store.setGap(q, .asked, in: p) }
                UndoCenter.shared.telling = t
            }
        }
    }

    @ViewBuilder private func who(_ r: ThingRef) -> some View {
        if let a = store.action(r) {
            WhoSheet(title: "Who should have it?", now: a.action.owner, me: { store.updateAction(meetingID: a.meeting.id, actionID: a.action.id, label: "Marked as mine") { $0.mine = true } }) { store.give(a.action, meetingID: a.meeting.id, to: $0) }
        } else if let l = store.line(r) {
            WhoSheet(title: l.item.kind == .ask ? "Who is it needed from?" : "Who should have it?", likely: store.likelyOwners(l.item, in: l.project.name), now: l.item.holder, me: { own(AppSettings.userName.isEmpty ? "Me" : AppSettings.userName, l) }) { own($0, l) }
        }
    }
    private func own(_ n: String, _ l: (item: ProjectStatus.Item, project: ProjectStatus)) {
        if l.item.kind == .risk { store.setRiskOwner(l.item.id, n, in: l.project.name) } else { store.setMilestoneOwner(l.item.id, n, in: l.project.name) }
    }
}

/// "I know the answer": kept with the question, used from then on.
private struct AnswerSheet: View {
    let question: String
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(question).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    TextField("The answer", text: $words, axis: .vertical).font(Theme.Pic.plain).lineLimit(3...8).focused($typing)
                        .padding(14).background(RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).fill(Theme.surface))
                    Text("I use it from now on, in briefs, reports and answers. Nothing secret, please.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground().navigationTitle("").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.setGap(question, .answered, answer: words, in: project); dismiss() }.disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear { words = store.project(named: project)?.gapState(question)?.answer ?? ""; typing = true }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}

/// Over everything a page knows.
struct DetailsHead: View {
    var body: some View { Text("Details").font(Theme.Pic.question).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader) }
}
