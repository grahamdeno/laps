import SwiftUI
#if os(iOS)
import MessageUI
#endif
#if os(macOS)
import AppKit
#endif

/// Talk an action through with Claude, and get an email draft or a meeting's details to finish in Mail (0.9.1).
/// The app never sends anything: Mail opens with the draft, and the user sends it (or doesn't).
struct ActionChatView: View {
    @Environment(\.openURL) private var openURL
    let actionID: UUID
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var discussion: Discussion
    @State private var text = ""
    @State private var working = false
    @State private var composing: Compose?
    @State private var put: CalendarPut?
    @State private var putting: UUID?
    @State private var askingEmail = false
    @State private var emailText = ""
    @State private var pendingMeeting: UUID?
    /// What happened when Mail couldn't open, or after Copy: shown on screen, not only to VoiceOver (Fable).
    @State private var notice: String?
    /// Something new to keep in Drive since the chat opened.
    @State private var changed = false
    @FocusState private var typing: Bool
    @StateObject private var voice = VoiceTalk()
    @State private var queued: NextQuestion?
    /// The answer whose changes were just read out loud: only those can take a spoken yes (0.62).
    @State private var readBack: UUID?
    @State private var stage: UUID?
    /// Selected words the next question is about (0.28).
    @State private var quote: AskQuote?
    @State private var asked = 0
    @State private var room: CGFloat = 0
    @State private var stopped: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var still

    struct Compose: Identifiable {
        let id = UUID()
        let turnID: UUID
        let to: [String]
        let subject: String
        let body: String
        var files: [URL] = []
    }

    /// Asked as soon as the chat opens, when it was opened for something in particular (0.10).
    private let start: String?

    init(actionID: UUID, meetingID: UUID, existing: Discussion?, start: String? = nil) {
        self.start = start
        self.actionID = actionID
        self.meetingID = meetingID
        var d = existing ?? Discussion(scope: .meeting(meetingID))
        d.actionID = actionID
        _discussion = State(initialValue: d)
    }

    private var busy: Bool { working || (discussion.turns.last.map { AskProgress.going[$0.id] != nil } ?? false) }
    private var meeting: Meeting? { store.meeting(meetingID) }
    private var action: ActionItem? { meeting?.actions?.first { $0.id == actionID } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if let action, let meeting { header(action, meeting) }
                            if discussion.turns.isEmpty { starters }
                            ForEach(Array(discussion.turns.enumerated()), id: \.element.id) { n, t in
                                VStack(alignment: .leading, spacing: 12) {
                                    if t.id == stage, n > 0 { EarlierButton { withAnimation(still ? nil : .snappy) { proxy.scrollTo(discussion.turns[n - 1].id, anchor: .bottom) } } }
                                    turn(t)
                                }
                                .modifier(AskStage(on: t.id == stage, height: room))
                                .id(t.id)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: 760, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                    .onChange(of: asked) { _, _ in
                        guard let id = stage else { return }
                        Task {
                            for wait in [60, 400] as [UInt64] {
                                try? await Task.sleep(nanoseconds: wait * 1_000_000)
                                guard stage == id else { return }
                                withAnimation(still ? nil : .snappy) { proxy.scrollTo(id, anchor: .top) }
                            }
                        }
                    }
                }
                inputBar
            }
            .environment(\.askSelected, { words in quote = AskQuote(words, from: "this conversation") })
            .screenBackground()
            .navigationTitle("Ask about this")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        // Asked before this chat was closed, answered since.
        .onChange(of: store.discussions) { _, list in
            if !working, let d = list.first(where: { $0.id == discussion.id }), d.updatedAt > discussion.updatedAt { discussion = d }
            if !busy { askQueued() }
        }
        // Opened again: the last thing said is at the top, with its answer under it.
        .onAppear { if stage == nil, start == nil, let id = discussion.turns.last?.id { stage = id; asked += 1 } }
        .task { if let start, !discussion.turns.contains(where: { $0.question == start }) { send(start) } }
        .onDisappear {
            queued = nil
            voice.cancel()
            // The thread and any drafts go onto the meeting's Google Doc when Drive is on, once per change.
            if changed, let m = meeting, discussion.turns.contains(where: { $0.answer != nil }) {
                GoogleDrive.shared.exportIfOn(m, store: store)
            }
        }
        .puttingOnCalendar($put) { said in if let putting { record(putting, outcome: said) }; say(said) }
        #if os(iOS)
        .sheet(item: $composing) { c in
            MailComposer(to: c.to, subject: c.subject, body: c.body, files: c.files) { outcome in
                record(c.turnID, outcome: outcome)
                composing = nil
            }
            .ignoresSafeArea()
            .interactiveDismissDisabled()
        }
        #endif
        .alert("Your work email", isPresented: $askingEmail) {
            TextField("you@work.com", text: $emailText)
                .emailContent()
            Button("Save") {
                let e = emailText.trimmingCharacters(in: .whitespacesAndNewlines)
                let id = pendingMeeting
                pendingMeeting = nil
                guard e.contains("@"), !e.contains(" ") else {
                    notice = "That doesn't look like an email address, so nothing was saved."
                    return
                }
                AppSettings.workEmail = e
                // Let the alert finish closing before Mail's sheet opens (Fable).
                if let id { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { open(id) } }
            }
            Button("Cancel", role: .cancel) { pendingMeeting = nil }
        } message: {
            Text("Meeting details go here so you can find a time with your calendar's scheduler. Kept on this \(Platform.deviceWord) only.")
        }
    }

    private func header(_ a: ActionItem, _ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("THE ACTION").sectionLabel()
            Text(a.text).font(Theme.heading()).foregroundStyle(Theme.ink)
            Text([a.owner, a.due.map { "said: \($0)" }, m.title].compactMap { $0 }.joined(separator: " · "))
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .glassCard()
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ask anything about it, get a draft to finish in Mail, or say it's done. Nothing is sent or changed until you say so.")
                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            FlowButtons {
                ForEach(["Draft an email for this", "Set up a meeting for this", "What's the next step?"], id: \.self) { s in
                    Button(s) { send(s) }.buttonStyle(SecondaryButtonStyle())
                }
            }
            Text("The action, its meeting's record, your glossary, people list and name go to the AI to answer.")
                .font(Theme.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    @ViewBuilder private func turn(_ t: Discussion.Turn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            QuestionBubble(text: t.question)
            if let a = t.answer { AnswerText(a) }
            if let e = t.error {
                HStack {
                    Text(e).font(Theme.caption).foregroundStyle(Theme.warning)
                    Button("Try again") { again(t.id) }.disabled(busy)
                }
            } else if t.answer == nil, let p = AskProgress.going[t.id] {
                AskWorking(progress: p)
            } else if t.answer == nil {
                Button(stopped.contains(t.id) ? "You stopped this one. Try again" : "No answer yet. Try again") { again(t.id) }.font(Theme.caption).frame(minHeight: 44)
            }
            if let c = t.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: keepChange) }
            if let d = t.draft { draftCard(t.id, d) }
        }
    }

    private func draftCard(_ id: UUID, _ d: MailDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(d.kind == .meeting ? "MEETING DETAILS" : "EMAIL DRAFT").sectionLabel()
            if d.kind == .meeting {
                Text(d.subject).font(Theme.heading()).foregroundStyle(Theme.ink)
                Text([d.length, d.repeats, d.when, d.to.isEmpty ? nil : "With \(d.to.joined(separator: ", "))"].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                if let p = d.purpose { Text(p).font(Theme.callout).foregroundStyle(Theme.ink) }
                ForEach(d.agenda ?? [], id: \.self) { Text("• " + $0).font(Theme.callout).foregroundStyle(Theme.ink) }
            } else {
                if !d.to.isEmpty { Text("To: \(d.to.joined(separator: ", "))").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                Text(d.subject).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                ReadingText(d.body)
            }
            FlowButtons {
                if d.kind == .email, d.to.count == 1, let address = store.knowHow.address(for: d.to[0]), let u = TeamsLink.chat(to: address, message: d.body) {
                    Button("Open in Teams") { Platform.pasteboardString = d.body; openURL(u); say("Opened in Teams. You press Send there.") }.buttonStyle(SecondaryButtonStyle())
                }
                if d.kind == .meeting {
                    Button("Put it on my calendar") { putting = id; put = CalendarPut(d, addresses: d.to.filter { !store.isMe($0) }.compactMap { store.knowHow.address(for: $0) }) }
                        .buttonStyle(PrimaryButtonStyle()).accessibilityHint("Opens a filled-in event for you to check and add")
                }
                Button(d.kind == .meeting ? "Email it to me" : "Open in Mail") { open(id) }
                    .buttonStyle(SmallButtonStyle(primary: d.kind == .email))
                    .accessibilityHint(d.kind == .meeting ? "Opens Mail with these details addressed to your work email" : "Opens Mail with this draft for you to finish and send")
                Button("Copy") {
                    Platform.pasteboardString = d.mailSubject + "\n\n" + mailBody(d)
                    say("Copied. Paste it into Mail.")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            if let notice { Text(notice).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if d.kind == .meeting, !AppSettings.workEmail.isEmpty {
                Button("Goes to \(AppSettings.workEmail) · Change") {
                    emailText = AppSettings.workEmail
                    askingEmail = true
                }
                .font(Theme.caption).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            let missing = d.to.filter { store.knowHow.address(for: $0) == nil }
            if d.kind == .email, !missing.isEmpty, d.openedAt == nil {
                Text("Add \(missing.joined(separator: ", ")) in Mail's To field; Mail finds their addresses.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if d.openedAt != nil {
                Text(d.record()).font(Theme.caption).foregroundStyle(Theme.live)
            }
            ThumbBar(kind: "draft", target: id.uuidString, text: d.kind == .meeting ? d.meetingDetails : "\(d.subject)\n\(d.body)", project: meeting.flatMap { action?.projects(in: $0).first }, meetingID: meeting?.id)
            Text("To change it, say what to change below.").font(Theme.caption).foregroundStyle(Theme.inkFaint)
        }
        .glassCard()
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            InlineUndo().padding(.horizontal, 16).padding(.top, 6)
            VoiceStatus(voice: voice, onStage: busy)
            if let next = queued { NextQuestionLine(next: next) { queued = nil } }
            if let quote { QuoteBar(quote: quote, send: { send($0) }, drop: { self.quote = nil }) }
            typeBar
        }
        .background(Theme.surface)
    }

    private var typeBar: some View {
        HStack(spacing: 8) {
            TextField(discussion.turns.isEmpty ? "What do you need?" : busy ? "You can ask the next one" : "Say what to change, or ask", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .submitLabel(.send)
                .returnSends($text) { send(text) }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            TalkButton(voice: voice, terms: heardTerms, send: spoke)
            SendOrStop(busy: busy, empty: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, label: "Send", send: { send(text) }, stop: stop)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
    }

    // MARK: Talking (0.9.7)

    private func heardTerms() -> [String] { store.projects.map(\.name) + store.people.map(\.name) + store.glossary.map(\.term) }

    /// Something said out loud. When an answer is still coming, it's asked next.
    private func spoke(_ said: String) {
        // A plain yes or no answers the one change just read back (0.37).
        if !busy, let answer = SpokenYes.read(said), let last = discussion.turns.indices.last, let c = SpokenYes.meant(discussion.turns[last], now: { store.chatChange($0) }) {
            let keep: (ChatChange) -> Void = { keepChange($0); settledAloud($0, last) }
            if answer == .yes { ChatChanges.apply(c, store: store, keep: keep) } else { ChatChanges.decline(c, keep: keep) }
        } else if !busy, let answer = SpokenYes.read(said), let last = discussion.turns.indices.last, readBack == discussion.turns[last].id {
            // Only the ones that were read out loud.
            let keep: (ChatChange) -> Void = { keepChange($0); settledAloud($0, last) }
            for c in SpokenYes.several(discussion.turns[last], now: { store.chatChange($0) }) { if answer == .yes { ChatChanges.apply(c, store: store, keep: keep) } else { ChatChanges.decline(c, keep: keep) } }
        }
        send(said, spoken: !voice.wasHeld)
    }

    /// The answer after it knows what happened, so it can go on to the next thing.
    private func settledAloud(_ c: ChatChange, _ turn: Int) {
        guard discussion.turns.indices.contains(turn), let j = discussion.turns[turn].changes?.firstIndex(where: { $0.id == c.id }) else { return }
        discussion.turns[turn].changes?[j] = c
    }

    private func askQueued() {
        guard let q = queued else { return }
        queued = nil
        send(q.text, spoken: q.spoken)
    }

    private func stop() {
        guard let t = discussion.turns.last, let p = AskProgress.going[t.id] else { return }
        p.stop()
        stopped.insert(t.id)
        working = false
        voice.stopSpeaking()
        if let q = queued { text = q.text; queued = nil }
        Platform.announce("Stopped")
    }

    private func again(_ id: UUID) {
        guard !busy else { return }
        stopped.remove(id)
        stage = id
        asked += 1
        run(id)
    }

    // MARK: Claude

    private func send(_ raw: String, spoken: Bool = false) {
        var q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if let about = quote {
            quote = nil
            q = about.with(q)
        }
        if busy {
            queued = .adding(q, spoken: spoken, to: queued)
            if !spoken { text = "" }
            return
        }
        if !spoken { text = "" }
        #if os(iOS)
        typing = false
        #endif
        let turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, scopeWords: meeting.map { "Action from \($0.title)" })
        discussion.turns.append(turn)
        stage = turn.id
        asked += 1
        store.saveDiscussion(discussion)
        // What was confirmed or undone since goes with the question.
        if let d = store.discussions.first(where: { $0.id == discussion.id }) { discussion = d }
        run(turn.id, spoken: spoken)
    }

    private func keepChange(_ c: ChatChange) {
        store.keepChange(c)
        changed = true
    }

    private func run(_ id: UUID, spoken: Bool = false) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == id }), let action, let meeting else { return }
        guard let client = ClaudeClient.current(deep: !spoken) else {
            discussion.turns[i].error = ClaudeError.noKey.userMessage
            store.saveDiscussion(discussion)
            return
        }
        discussion.turns[i].error = nil
        var asked = ActionChatPrompt.request(action: action, meeting: meeting, question: discussion.turns[i].question,
                                               earlier: Array(discussion.turns[..<i]), glossary: store.glossary,
                                               people: store.people, readerName: AppSettings.userName,
                                               standing: store.standingText(about: action.text + " " + discussion.turns[i].question,
                                                                            projects: action.projects(in: meeting), action: action.id, area: action.area) + store.learned.styleText("draft"),
                                               others: store.actionsNear(action, in: meeting), sheet: store.shortNames(store.sheet(action.id)?.text() ?? ""))
        if spoken { asked.instructions += VoicePrompt.text }
        let request = asked
        working = true
        let voice = self.voice
        let aloud: Int? = spoken ? voice.startReply() : nil
        let progress = AskProgress(id, now: "Reading the meeting's record")
        if aloud == nil { Platform.announce("Working on it") }
        let heard: @MainActor @Sendable (String) -> Void = { more in
            progress.hear(more)
            if let aloud { voice.hear(aloud, more) }
        }
        progress.work(Task {
            var reply: String?
            var failure: String?
            do { reply = try await client.send(request, onText: heard) } catch { failure = ClaudeClient.message(for: error) }
            guard progress.isGoing else { return }
            progress.finish()
            if let j = discussion.turns.firstIndex(where: { $0.id == id }) {
                if let reply {
                    let r = ChatProposal.read(reply, in: store.chatRecords(this: actionID, addTo: meetingID), receipt: discussion.turns.prefix(j).suffix(2).contains { ($0.changes ?? []).contains { store.chatChange($0).state == "done" } })
                    let p = ActionChatReply.parse(r.text)
                    discussion.turns[j].answer = p.answer
                    discussion.turns[j].changes = r.changes.isEmpty ? nil : r.changes
                    var draft = p.draft
                    // Names go to the AI short ("Dana R."); the draft gets the full name back, so Mail can find it (0.9.5).
                    draft?.to = (p.draft?.to ?? []).map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 }
                    discussion.turns[j].draft = draft
                    changed = true
                } else {
                    discussion.turns[j].error = failure
                }
                store.saveDiscussion(discussion)
            }
            if let aloud {
                let t = discussion.turns.first { $0.id == id }
                let cards = !(t?.changes ?? []).isEmpty
                var extra: String? = failure
                if extra == nil, SpokenYes.meant(t, now: { store.chatChange($0) }) != nil { extra = "Say yes to do it." }
                let several = SpokenYes.several(t, now: { store.chatChange($0) })
                if extra == nil, !several.isEmpty, let t { readBack = t.id; extra = SpokenYes.readBack(several) }
                if extra == nil, cards { extra = "Tap the card to confirm." }
                if extra == nil, t?.draft != nil { extra = "The draft is on your screen." }
                voice.finish(aloud, extra: extra)
            }
            if aloud == nil { Platform.announce(failure == nil ? "The answer is ready" : "It didn't work") }
            working = false
            askQueued()
        })
    }

    // MARK: Mail

    private func mailBody(_ d: MailDraft) -> String {
        d.mailBody(action: action?.text ?? "", meetingTitle: meeting?.title ?? "", meetingDate: meeting?.startedAt ?? Date(),
                   invite: d.to.compactMap { store.knowHow.address(for: $0) })
    }

    private func open(_ turnID: UUID) {
        guard let d = discussion.turns.first(where: { $0.id == turnID })?.draft else { return }
        // Addresses the app knows from the user's calendar (0.10); Mail finds the rest by name.
        var to = d.to.compactMap { store.knowHow.address(for: $0) }
        if d.kind == .meeting {
            guard !AppSettings.workEmail.isEmpty else {
                emailText = ""
                pendingMeeting = turnID
                askingEmail = true
                return
            }
            to = [AppSettings.workEmail]
        }
        // A meeting comes with a file Outlook opens (0.44).
        let event = d.kind == .meeting ? PutOnCalendar.file(d) : (note: "", files: [])
        let body = event.note + mailBody(d)
        #if os(iOS)
        guard MFMailComposeViewController.canSendMail() else {
            Platform.pasteboardString = d.mailSubject + "\n\n" + mailBody(d)
            say("Mail isn't set up on this device, so the draft was copied instead. Paste it into a new email.")
            return
        }
        // Kept even if the sheet closes without Mail saying how it ended; Mail's answer replaces it (Fable).
        record(turnID, outcome: "Opened in Mail")
        composing = Compose(turnID: turnID, to: to, subject: d.mailSubject, body: body, files: event.files)
        #else
        if MacMail.open(to: to, subject: d.mailSubject, body: body, files: event.files) {
            record(turnID, outcome: "Opened in Mail")
        } else {
            Platform.pasteboardString = d.mailSubject + "\n\n" + mailBody(d)
            say("Mail isn't set up on this Mac, so the draft was copied instead. Paste it into a new email.")
        }
        #endif
    }

    private func record(_ turnID: UUID, outcome: String) {
        guard let i = discussion.turns.firstIndex(where: { $0.id == turnID }), discussion.turns[i].draft != nil else { return }
        discussion.turns[i].draft?.openedAt = Date()
        discussion.turns[i].draft?.outcome = outcome
        store.saveDiscussion(discussion)
        changed = true
    }

    private func say(_ s: String) {
        notice = s
        Platform.announce(s)
    }
}

/// An email ready to hand to Mail (0.10).
struct OutgoingMail: Identifiable, Equatable {
    let id = UUID()
    let to: [String]
    let subject: String
    let body: String
    /// Files to attach (0.30), read when Mail opens.
    var files: [URL] = []
    /// The same words set out, with boxes to copy from (0.83). Nil: plain.
    var html: String? = nil
}

extension View {
    /// Opens Mail with the draft when one is set. `outcome` is what Mail said; `notice` is for the screen when Mail isn't
    /// set up and the draft was copied instead. The user sends it, or doesn't.
    func mailing(_ mail: Binding<OutgoingMail?>, notice: @escaping (String) -> Void, outcome: @escaping (String) -> Void) -> some View {
        modifier(MailOut(mail: mail, notice: notice, outcome: outcome))
    }
}

private struct MailOut: ViewModifier {
    @Binding var mail: OutgoingMail?
    let notice: (String) -> Void
    let outcome: (String) -> Void
    @State private var showing: OutgoingMail?

    func body(content: Content) -> some View {
        content
            .onChange(of: mail) { _, m in
                guard let m else { return }
                mail = nil
                open(m)
            }
            #if os(iOS)
            .sheet(item: $showing) { m in
                MailComposer(to: m.to, subject: m.subject, body: m.body, files: m.files, html: m.html) { said in
                    showing = nil
                    outcome(said)
                }
                .ignoresSafeArea()
                .interactiveDismissDisabled()
            }
            #endif
    }

    private func open(_ m: OutgoingMail) {
        #if os(iOS)
        if MFMailComposeViewController.canSendMail() { showing = m; return }
        #else
        if MacMail.open(to: m.to, subject: m.subject, body: m.body, files: m.files, html: m.html) {
            outcome("Opened in Mail")
            return
        }
        #endif
        Platform.pasteboardString = m.subject + "\n\n" + m.body
        notice("Mail isn't set up on this \(Platform.deviceWord), so the details were copied instead. Paste them into a new email." + (m.files.isEmpty ? "" : " Share the files from here, and attach them."))
    }
}

/// An email's words as a link a mail app opens (0.74).
enum MailLink {
    static func url(to: [String], subject: String, body: String) -> URL? {
        // Only letters, digits and these: "+", "&" and "?" would be read as part of the link.
        var plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        plain.insert(charactersIn: "-._~")
        func safe(_ s: String, _ more: String = "") -> String { s.addingPercentEncoding(withAllowedCharacters: plain.union(CharacterSet(charactersIn: more))) ?? "" }
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        return URL(string: "mailto:" + to.map { safe($0, "@") }.joined(separator: ",") + "?subject=" + safe(subject) + "&body=" + safe(lines))
    }
}

#if os(macOS)
/// A new email in a mail app (0.74). A Mac whose email app was set to its browser opened Safari instead, with nothing to send from:
/// then it's Mail, else Outlook. The web address only asks which app is the browser; nothing is opened there.
@MainActor
enum MacMail {
    static func open(to: [String], subject: String, body: String, files: [URL], html: String? = nil) -> Bool {
        let w = NSWorkspace.shared
        func app(_ link: String) -> URL? { URL(string: link).flatMap { w.urlForApplication(toOpen: $0) } }
        let usual = app("mailto:someone")
        if files.isEmpty, usual == nil || usual == app("https://console.anthropic.com"),
           let mail = ["com.apple.mail", "com.microsoft.Outlook"].lazy.compactMap({ w.urlForApplication(withBundleIdentifier: $0) }).first,
           let link = MailLink.url(to: to, subject: subject, body: body) {
            w.open([link], withApplicationAt: mail, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        let service = NSSharingService(named: .composeEmail), set = html.flatMap { NSAttributedString(html: Data($0.utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil) }, items = ([set ?? body] as [Any]) + files
        service?.recipients = to
        service?.subject = subject
        guard service?.canPerform(withItems: items) == true else { return false }
        service?.perform(withItems: items)
        return true
    }
}
#endif

#if os(iOS)
/// Apple's mail sheet, filled in. The user edits, sends or cancels; the app is told only which.
struct MailComposer: UIViewControllerRepresentable {
    let to: [String]
    let subject: String
    let body: String
    var files: [URL] = []
    var html: String? = nil
    let done: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients(to)
        vc.setSubject(subject)
        vc.setMessageBody(html ?? body, isHTML: html != nil)
        if !AppSettings.sendFrom.isEmpty { vc.setPreferredSendingEmailAddress(AppSettings.sendFrom) }
        for f in files { if let d = try? Data(contentsOf: f) { vc.addAttachmentData(d, mimeType: f.pathExtension == "ics" ? "text/calendar" : "text/csv", fileName: f.lastPathComponent) } }
        return vc
    }

    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let done: (String) -> Void
        init(done: @escaping (String) -> Void) { self.done = done }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            switch result {
            case .sent: done("Sent")
            case .saved: done("Saved as a draft in Mail")
            case .failed: done("Mail couldn't send it")
            default: done("Not sent")
            }
        }
    }
}
#endif

extension View {
    /// Email fields: the email keyboard and autofill on iPhone and iPad.
    func emailContent() -> some View {
        #if os(iOS)
        return self.keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never)
        #else
        return self
        #endif
    }
}
