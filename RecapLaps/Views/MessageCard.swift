import SwiftUI

/// A message Jonas wrote in a discussion (0.36): read it, change it on the next page, and send it yourself in Teams or Mail.
struct MessageCard: View {
    let draft: MailDraft
    var busy = false
    let sent: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var telling: Tell?

    var body: some View {
        DeskCard(title: draft.to.isEmpty ? "A MESSAGE" : "A MESSAGE TO \(NextStep.list(draft.to.map(Tell.first)).uppercased())") {
            Text(draft.body).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                ForEach(draft.to.prefix(3), id: \.self) { n in
                    Button("Send to \(Tell.first(n))") { go(n) }.buttonStyle(SmallButtonStyle(primary: n == draft.to.first))
                }
                Menu(draft.to.isEmpty ? "Send to" : "Someone else") { ForEach(store.everyone.filter { !store.isMe($0) }, id: \.self) { n in Button(n) { go(n) } } }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                Button("Copy") { Platform.pasteboardString = draft.body; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
            }
            .disabled(busy)
            Text(draft.openedAt.map { "Opened at \($0.clock)" } ?? "Teams or Mail, your choice next. You press Send.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .sheet(item: $telling) { t in
            TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle()
        }
    }

    private func go(_ n: String) {
        var t = Tell(who: n, project: "", words: draft.body, subject: draft.subject)
        t.done = { sent() }
        telling = t
    }
}
