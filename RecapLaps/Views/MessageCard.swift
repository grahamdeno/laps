import SwiftUI

/// A message Jonas wrote in a discussion (0.36): read it, change it on the next page, and send it yourself in Teams or Mail. One to the user themself opens in
/// Mail, addressed to their work email (0.75).
struct MessageCard: View {
    let draft: MailDraft
    var busy = false
    /// One of several: its first words, and the rest a tap away.
    var folded = false
    /// What Today was about when it was asked for.
    var matter: String? = nil
    let sent: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var telling: Tell?
    @State private var mail: OutgoingMail?
    @State private var read = false
    @State private var asking = false
    @State private var typed = ""
    @State private var notice: String?

    private var toMe: Bool { !draft.to.isEmpty && draft.to.allSatisfy { ["me", "myself", "the reader"].contains($0.lowercased()) || store.isMe($0) } }
    private var title: String {
        if toMe { return "AN EMAIL TO YOU" }
        return draft.to.isEmpty ? "A MESSAGE" : "A MESSAGE TO \(NextStep.list(draft.to.map(Tell.first)).uppercased())"
    }

    var body: some View {
        DeskCard(title: title) {
            if toMe, !draft.subject.isEmpty { Text(draft.subject).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            if folded, !read {
                Text(draft.body).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            } else { ReadingText(draft.body) }
            FlowButtons {
                if toMe {
                    Button("Open in Mail") { toMyself() }.buttonStyle(SmallButtonStyle(primary: true))
                } else {
                    ForEach(draft.to.prefix(3), id: \.self) { n in
                        Button("Send to \(Tell.first(n))") { go(n) }.buttonStyle(SmallButtonStyle(primary: n == draft.to.first))
                    }
                }
                if folded, !read { Button("Read it") { read = true }.buttonStyle(SmallButtonStyle(primary: false)) }
                if !toMe, !folded || read {
                    Menu(draft.to.isEmpty ? "Send to" : "Someone else") { ForEach(store.everyone.filter { !store.isMe($0) }, id: \.self) { n in Button(n) { go(n) } } }
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                }
                if !folded || read { Button("Copy") { Platform.pasteboardString = draft.body; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
            .disabled(busy)
            Text(notice ?? draft.openedAt.map { "Opened at \($0.clock)" } ?? (toMe ? "Goes to your work address. You press Send." : "Teams or Mail, your choice next. You press Send.")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .sheet(item: $telling) { t in
            TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle()
        }
        .mailing($mail, notice: { notice = $0 }, outcome: { said in
            guard said != "Not sent", !said.hasPrefix("Mail couldn") else { if said != "Not sent" { notice = said + "." }; return }
            notice = said + "."
            sent()
            if toMe { var h = Handed.toMe(subject: draft.subject, body: draft.body); h.matter = matter; store.handOver(h) }
        })
        .alert("Your work email", isPresented: $asking) {
            TextField("you@work.com", text: $typed).emailContent()
            Button("Continue") {
                let e = typed.trimmingCharacters(in: .whitespaces)
                guard e.contains("@") else { notice = "That doesn\u{2019}t look like an email address."; return }
                AppSettings.workEmail = e
                toMyself()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It goes here, to you. It\u{2019}s kept on this \(Platform.deviceWord) only.") }
    }

    private func toMyself() {
        guard !AppSettings.workEmail.isEmpty else { asking = true; return }
        mail = OutgoingMail(to: [AppSettings.workEmail], subject: draft.subject.isEmpty ? "From Jonas" : draft.subject, body: draft.body)
    }

    private func go(_ n: String) {
        var t = Tell(who: n, project: "", words: draft.body, subject: draft.subject)
        t.done = { sent() }
        telling = t
    }
}
