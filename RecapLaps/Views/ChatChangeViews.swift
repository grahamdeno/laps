import SwiftUI

/// The changes a chat proposed (0.9.6): each shows the exact item and waits for a tap, then becomes a receipt.
struct ChatChangeCards: View {
    let changes: [ChatChange]
    let keep: (ChatChange) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var undo = UndoCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(changes) { c in card(store.chatChange(c)) }
        }
    }

    @ViewBuilder private func card(_ c: ChatChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if c.isWaiting {
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                    words(c)
                }
                .accessibilityElement(children: .combine)
                FlowButtons {
                    Button(c.button) { ChatChanges.apply(c, store: store, keep: keep) }
                        .buttonStyle(PrimaryButtonStyle())
                    Button(c.declineButton) { ChatChanges.decline(c, keep: keep) }
                        .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Label(line(c), systemImage: symbol(c))
                        .font(Theme.callout.weight(.semibold))
                        .foregroundStyle(tint(c))
                    Spacer(minLength: 0)
                    if c.state == "done", let e = ChatChanges.undoEntry(c.id), undo.recent.contains(where: { $0.id == e }) {
                        Button("Undo") { undo.undo(e) }
                            .font(Theme.callout.weight(.semibold))
                            .foregroundStyle(Theme.accentText)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Undo: \(c.receipt)")
                    }
                }
                words(c)
                if c.state == "done", let note = c.note { Text(note).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
    }

    @ViewBuilder private func words(_ c: ChatChange) -> some View {
        Text(c.item).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        if let d = c.detail {
            Text(d).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(c.spokenDetail ?? d)
        }
        if let f = c.from { Text(f).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        if c.isWaiting, c.writtenByAI {
            Text("Written by the AI from your message.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func line(_ c: ChatChange) -> String {
        let time = c.at.map { ", \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        switch c.state {
        case "done": return c.receipt + time
        case "undone": return "Undone" + time
        case "failed": return c.note ?? "That couldn't be changed."
        default: return "Nothing changed"
        }
    }

    private func tint(_ c: ChatChange) -> Color {
        switch c.state {
        case "done": return Theme.live
        case "failed": return Theme.warning
        default: return Theme.inkSecondary
        }
    }

    private func symbol(_ c: ChatChange) -> String {
        switch c.state {
        case "done": return "checkmark.circle.fill"
        case "undone": return "arrow.uturn.backward"
        case "failed": return "exclamationmark.triangle"
        default: return "minus.circle"
        }
    }
}
