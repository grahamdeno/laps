import SwiftUI

/// The changes a chat proposed (0.9.6): each shows the exact item and waits for a tap, then becomes a receipt.
struct ChatChangeCards: View {
    let changes: [ChatChange]
    let keep: (ChatChange) -> Void
    /// The user is putting a card in their own words: the screen brings its buttons into view (0.18).
    var onEdit: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var undo = UndoCenter.shared

    /// Several at once (0.17): unticked ones are left as they are.
    @State private var skip: Set<UUID> = []
    /// The wording the user is putting their own way, by change.
    @State private var editing: [UUID: String] = [:]

    var body: some View {
        let now = changes.map { store.chatChange($0) }
        let waiting = now.filter(\.isWaiting)
        VStack(alignment: .leading, spacing: 8) {
            if waiting.count > 1 {
                group(waiting)
                ForEach(now.filter { !$0.isWaiting }) { c in card(c) }
            } else {
                ForEach(now) { c in card(c) }
            }
            // All of what was said, taken back at once (0.62). Each still has its own.
            let undoable = now.filter { $0.state == "done" }.compactMap { ChatChanges.undoEntry($0.id) }.filter { e in undo.recent.contains { $0.id == e } }
            if undoable.count > 1 {
                Button("Undo all \(undoable.count)") { for e in undo.recent.map(\.id) where undoable.contains(e) { undo.undo(e) } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
        }
    }

    /// One list, one yes. Each change still has its own receipt and its own Undo.
    private func group(_ list: [ChatChange]) -> some View {
        let taking = list.filter { !skip.contains($0.id) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Here\u{2019}s what I\u{2019}ll change:").font(Theme.Pic.text).foregroundStyle(Theme.ink)
            ForEach(list) { c in
                let on = !skip.contains(c.id)
                Button { if on { skip.insert(c.id) } else { skip.remove(c.id) } } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.title.replacingOccurrences(of: "?", with: "")).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            words(c)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                Rectangle().fill(Theme.hairline).frame(height: 0.5)
            }
            FlowButtons {
                Button(taking.count == list.count ? "Yes, do it" : taking.count == 1 ? "Yes, do 1" : "Yes, do these \(taking.count)") {
                    for c in list {
                        if skip.contains(c.id) { ChatChanges.decline(c, keep: keep) } else { ChatChanges.apply(c, store: store, keep: keep) }
                    }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(taking.isEmpty)
                Button("None of them") { for c in list { ChatChanges.decline(c, keep: keep) } }.buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
    }

    /// A change with the user's own wording in it.
    private func reworded(_ c: ChatChange) -> ChatChange {
        guard let t = editing[c.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return c }
        var out = c
        if c.value == nil { out.item = t } else { out.value = t }
        return out
    }

    @ViewBuilder private func card(_ c: ChatChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if c.isWaiting {
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                    words(c)
                }
                .accessibilityElement(children: .combine)
                if editing[c.id] != nil {
                    TextField("The words", text: Binding(get: { editing[c.id] ?? "" }, set: { editing[c.id] = $0 }), axis: .vertical)
                        .font(Theme.callout).lineLimit(1...5).padding(10)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                }
                FlowButtons {
                    Button(c.button) { ChatChanges.apply(reworded(c), store: store, keep: keep) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(editing[c.id]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true)
                    if c.hasWording, editing[c.id] == nil {
                        Button("Change it") { editing[c.id] = c.value ?? c.item; onEdit() }.buttonStyle(SecondaryButtonStyle())
                    }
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
        if c.isMerge { ForEach([c.item] + (c.also ?? []), id: \.self) { t in bullet(t) } } else { plain(c) }
        rest(c)
    }

    private func bullet(_ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "arrow.triangle.merge").font(Theme.caption2).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            Text(t).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ c: ChatChange) -> some View {
        Text(store.named(c.item)).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func rest(_ c: ChatChange) -> some View {
        if let d = c.detail {
            Text(store.named(d)).font(c.isMerge ? Theme.callout.weight(.semibold) : Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(c.spokenDetail ?? d)
        }
        if let f = c.from { Text(store.named(f)).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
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
