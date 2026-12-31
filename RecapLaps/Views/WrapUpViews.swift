import SwiftUI

// The wrap-up (0.66): what was settled, who does what, what's open. Built while the meeting goes on, read out before people leave, and sent after.

/// Its lines, the same during the meeting and after it.
struct WrapLines: View {
    let wrap: WrapUp
    var fix: ((WrapUp.Line) -> Void)?
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !wrap.headline.isEmpty { Text(store.named(wrap.headline)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            ForEach(WrapUp.Kind.allCases, id: \.self) { k in
                let list = wrap.shown(k)
                if !list.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(k.title).font(k == .talked ? Theme.Pic.subStrong : Theme.Pic.question).foregroundStyle(k == .talked ? Theme.inkSecondary : Theme.ink).accessibilityAddTraits(.isHeader)
                        ForEach(list) { l in
                            if let fix { Button { fix(l) } label: { row(l) }.buttonStyle(.plain).accessibilityHint("Opens it to correct") } else { row(l) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ l: WrapUp.Line) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if l.addedAt != nil, !l.isGone {
                    Text("NEW").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.link).padding(.horizontal, 5).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous).strokeBorder(Theme.link, lineWidth: 1))
                }
                Text(store.named((l.ticket.map { "\($0): " } ?? "") + l.text)).font(l.kind == .talked ? Theme.Pic.sub : Theme.Pic.text).foregroundStyle(l.isGone || l.kind == .talked ? Theme.inkSecondary : Theme.ink).strikethrough(l.isGone)
            }
            if l.isGone { Text("No longer open, \(l.goneAt?.clock ?? "")").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            else {
                if l.kind == .action {
                    // What's missing is said in words, not only colour.
                    (Text(l.owner.map { store.named($0) } ?? AttributedString("No owner")).foregroundColor(l.owner == nil ? Theme.warning : Theme.inkSecondary) + Text(". ").foregroundColor(Theme.inkSecondary)
                        + Text(l.due ?? "No date").foregroundColor(l.due == nil ? Theme.warning : Theme.inkSecondary)).font(Theme.Pic.sub)
                }
                if let w = l.was { (Text(w).strikethrough() + Text(". Changed \(l.changedAt?.clock ?? "")")).font(Theme.Pic.sub).foregroundColor(Theme.inkSecondary) }
                if let h = l.heard { Text("You fixed this. Later I heard: \(h)").font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
            }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.vertical, 5).contentShape(Rectangle())
    }
}

/// During the meeting: beside it on iPad and Mac, in the brief's place on iPhone.
struct WrapPanel: View {
    @ObservedObject var session: MeetingSession
    @EnvironmentObject private var store: MeetingStore
    @State private var fixing: WrapUp.Line?
    @State private var aloud: Aloud?
    @State private var copied = false
    struct Aloud: Identifiable { var id = UUID(); var lines: [String]; var changesOnly: Bool }

    var body: some View {
        let w = session.meeting.wrap ?? WrapUp(), n = w.changes.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if session.wrapping { ProgressView().controlSize(.small) }
                TimelineView(.periodic(from: .now, by: 20)) { c in
                    Text(session.wrapping ? "Bringing it up to date" : state(w, n, c.date)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 0)
                if !w.isEmpty { Button(copied ? "Copied" : "Copy") { copy(w) }.buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minWidth: 44, minHeight: 44).accessibilityHint("To paste in the Teams chat") }
            }
            .frame(minHeight: 44)
            if let p = session.wrapProblem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                if w.isEmpty { Text("What gets settled shows here: decisions, who does what, and what\u{2019}s still open. The back and forth stays out.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
                else { WrapLines(wrap: w, fix: { fixing = $0 }).padding(.bottom, 10) }
            }
            .scrollBounceBehavior(.basedOnSize)
            if w.wrappedAt != nil, n > 0 {
                HStack(spacing: 9) {
                    Button("Read the \(n) \(n == 1 ? "change" : "changes")") { aloud = .init(lines: w.changesAloud, changesOnly: true) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("All of it") { read() }.buttonStyle(SmallButtonStyle(primary: false))
                }
            } else {
                Button { read() } label: { Text("Wrap up now").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(SecondaryButtonStyle()).disabled(session.wrapping)
                    .accessibilityHint("Adds the last few minutes and gives you words to read out. Recording goes on.")
            }
        }
        .onAppear { session.openWrap() }
        .sheet(item: $fixing) { l in WrapFix(line: l, save: { t, o, d, k in session.fixWrap(l.id, text: t, owner: o, due: d, kind: k) }, drop: { session.dropWrap(l.id) }).environmentObject(store).sheetStyle() }
        .sheet(item: $aloud) { a in ReadAloud(lines: a.lines, changesOnly: a.changesOnly).environmentObject(store).sheetStyle() }
    }

    private func state(_ w: WrapUp, _ n: Int, _ now: Date) -> String {
        if let at = w.wrappedAt { return n == 0 ? "Wrapped up \(at.clock). Changes from here are marked" : "\(n) \(n == 1 ? "change" : "changes") since \(at.clock)" }
        guard let u = w.updatedAt else { return "Only what\u{2019}s settled" }
        let m = Int(now.timeIntervalSince(u) / 60)
        return m < 1 ? "Up to date" : "Updated \(m) \(m == 1 ? "minute" : "minutes") ago"
    }

    private func read() {
        Task {
            await session.wrapUpNow()
            guard session.wrapProblem == nil, let w = session.meeting.wrap, !w.isEmpty else { return }
            aloud = .init(lines: w.aloud(isMe: { store.isMe($0) }), changesOnly: false)
        }
    }

    private func copy(_ w: WrapUp) {
        Platform.pasteboardString = w.text(title: session.meeting.title, day: ShelfView.day(session.meeting.startedAt))
        copied = true
        Platform.announce("Copied")
        Task { try? await Task.sleep(nanoseconds: 2_000_000_000); copied = false }
    }
}

/// Large, to read from while people listen.
struct ReadAloud: View {
    let lines: [String]
    let changesOnly: Bool
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(changesOnly ? "What changed since" : "Read this out").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in Text(store.named(l)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                Text("Still recording. Corrections people make now go in by themselves, and are marked.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                WideButton("Done") { dismiss() }
            }
            .padding(22).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground().presentationDetents([.large])
    }
}

/// One line put right. The user's words win from then on.
struct WrapFix: View {
    let line: WrapUp.Line
    let save: (String, String?, String?, WrapUp.Kind) -> Void
    let drop: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var owner = ""
    @State private var due = ""
    @State private var kind = WrapUp.Kind.action

    var body: some View {
        NavigationStack {
            Form {
                Section("What") { TextField("What", text: $text, axis: .vertical) }
                Section { Picker("It is", selection: $kind) { Text("Decided").tag(WrapUp.Kind.decided); Text("Something to do").tag(WrapUp.Kind.action); Text("Still open").tag(WrapUp.Kind.open); Text("Only talked about").tag(WrapUp.Kind.talked) } }
                if kind == .action {
                    OwnerPicker(owner: $owner)
                    Section("When") { TextField("Friday, Jan 5, end of the week", text: $due) }
                }
                if let h = line.heard { Section("Heard later") { Text(h) } }
                Section { Button("Take it out", role: .destructive) { drop(); dismiss() } }
            }
            .scrollContentBackground(.hidden).screenBackground().navigationTitle("Put it right").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        func v(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
                        save(v(text) ?? line.text, kind == .action ? v(owner) : line.owner, kind == .action ? v(due) : line.due, kind)
                        dismiss()
                    }
                }
            }
            .onAppear { text = line.text; owner = line.owner ?? ""; due = line.due ?? ""; kind = line.kind }
        }
        .frame(minWidth: 320, minHeight: 420)
    }
}

/// After the meeting: what was read out, ready to send. A clean copy, or one that shows what changed.
struct WrapCard: View {
    let meeting: Meeting
    @EnvironmentObject private var store: MeetingStore
    @State private var marked = false
    @State private var open = false
    @State private var copied = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?

    var body: some View {
        if let w = meeting.wrap, !w.isEmpty {
            let n = w.changes.count, day = ShelfView.day(meeting.startedAt)
            VStack(alignment: .leading, spacing: 10) {
                PicLabel("YOUR WRAP-UP")
                Text(store.named(w.headline.isEmpty ? "Ready to send" : w.headline)).font(Theme.Pic.item).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if n > 0 { Text("\(n) \(n == 1 ? "thing" : "things") changed after you read it out.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if open { WrapLines(wrap: w).padding(.top, 6) }
                FlowButtons {
                    Button(copied ? "Copied" : "Copy for Teams") { Platform.pasteboardString = w.text(title: meeting.title, day: day, marked: marked); copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Email it") { mail = OutgoingMail(to: [], subject: "\(meeting.title), \(day): what we settled", body: w.text(title: meeting.title, day: day, marked: marked)) }.buttonStyle(SmallButtonStyle(primary: false))
                    if n > 0 { Button(marked ? "Clean copy" : "Show changes") { marked.toggle(); copied = false }.buttonStyle(SmallButtonStyle(primary: false)) }
                    Button(open ? "Close" : "See it") { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if marked { Text("The copy says what each changed line was.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            .mailing($mail, notice: { notice = $0 }, outcome: { _ in })
        }
    }
}
