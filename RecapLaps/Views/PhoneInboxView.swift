import SwiftUI

/// The Inbox on iPhone (0.10): the same sections as the iPad and Mac, each item with its most likely next step.
struct PhoneInboxView: View {
    let openArea: (String) -> Void
    let openStatus: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var opened: Set<String> = []
    @State private var scheduling: Target?
    @State private var noting: Target?
    @State private var chatting: Target?

    struct Target: Identifiable { var id: UUID { item.id }; let item: ActionItem; let meetingID: UUID }

    var body: some View {
        let all = store.inbox
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                deskTitle("Inbox", all.isEmpty ? "Nothing to decide" : Inbox.needYou(all) == 0 ? "Nothing needs you now" : Inbox.needWords(Inbox.needYou(all)))
                InboxPrompts()
                ForEach(all) { s in section(s) }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("Inbox")
        .inlineTitle()
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
        .sheet(item: $scheduling) { ScheduleSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
        .sheet(item: $noting) { NoteSheet(action: $0.item, meetingID: $0.meetingID, moves: $0.item.isMaybe).environmentObject(store).sheetStyle() }
        .sheet(item: $chatting) { t in
            ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id })
                .environmentObject(store).sheetStyle()
        }
    }

    @ViewBuilder private func section(_ s: Inbox.Section) -> some View {
        // Maybe folds here: a phone shows a few at a time, and its count says what's inside.
        let folds = s.foldable || s.kind == .maybe
        let isOpen = !folds || opened.contains(s.id)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                guard folds else { return }
                if opened.contains(s.id) { opened.remove(s.id) } else { opened.insert(s.id) }
            } label: {
                HStack {
                    Text("\(s.title.uppercased()) · \(s.entries.count)").sectionLabel()
                    Spacer()
                    if folds { Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                }
                .frame(minHeight: folds ? 44 : 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(folds ? (isOpen ? "Open" : "Folded") : "")
            .accessibilityAddTraits(.isHeader)
            if isOpen { ForEach(s.entries) { entry($0, s.kind) } }
        }
    }

    @ViewBuilder private func entry(_ e: Inbox.Entry, _ kind: Inbox.Section.Kind) -> some View {
        switch e {
        case .action(let mid, let a): action(a, mid, kind)
        case .project(let name, let changes):
            Button { openStatus(name) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(Inbox.changeLine(ChangeLines(changes, on: store.project(named: name)))).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                .glassCard()
            }
            .buttonStyle(.plain)
        case .jira(let n):
            VStack(alignment: .leading, spacing: 2) {
                (store.jira.keyText(n.key) + Text(" \(n.summary)")).font(Theme.callout).foregroundStyle(Theme.ink)
                Text(n.problem).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                Button("Not now") { store.jiraSnooze(n.id) }.font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .glassCard()
        }
    }

    private func action(_ a: ActionItem, _ mid: UUID, _ kind: Inbox.Section.Kind) -> some View {
        let t = Target(item: a, meetingID: mid)
        let handed = kind == .underway ? store.handoffs.first { $0.id == a.id } : nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(a.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(handed?.words ?? [a.mine == true ? nil : a.owner, store.meeting(mid)?.title, a.due].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            ForEach(store.notes(on: a.id)) { NoteRow(note: $0) }
            if kind == .unowned { WhoToAskCard(item: a, meetingID: mid, openArea: openArea) }
            FlowButtons {
                if handed != nil {
                    Button("Done") { store.setAction(meetingID: mid, actionID: a.id, done: true) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Open the draft") { chatting = t }.buttonStyle(SmallButtonStyle(primary: false))
                } else if a.isMaybe {
                    Button("To Actions") {
                        store.updateAction(meetingID: mid, actionID: a.id, label: "Moved to Actions") { $0.kind = "action" }
                        store.decide([a.id], label: "Decided")
                    }
                    .buttonStyle(SmallButtonStyle(primary: true))
                    Button("Keep in Maybe") { store.decide([a.id], label: "Kept: \(a.text)") }.buttonStyle(SmallButtonStyle(primary: false))
                } else {
                    if NextStep.needsMeeting(a.text) {
                        Button("Schedule it") { scheduling = t }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                    Button("Looks right") { store.decide([a.id], label: "Kept: \(a.text)") }.buttonStyle(SmallButtonStyle(primary: !NextStep.needsMeeting(a.text)))
                    Button("Done") {
                        store.setAction(meetingID: mid, actionID: a.id, done: true)
                        store.decide([a.id], label: "Done: \(a.text)")
                    }
                    .buttonStyle(SmallButtonStyle(primary: false))
                }
                Menu {
                    Button { noting = t } label: { Label("Add a note", systemImage: "note.text.badge.plus") }
                    Button { scheduling = t } label: { Label("Schedule a meeting", systemImage: "calendar.badge.plus") }
                    Button { chatting = t } label: { Label("Ask about this", systemImage: "bubble.left.and.text.bubble.right") }
                    Button { store.dismissAction(meetingID: mid, actionID: a.id, reason: "discussion") } label: { Label("Not an action", systemImage: "xmark.circle") }
                } label: {
                    Image(systemName: "ellipsis").font(Theme.callout).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel("More for this item")
            }
        }
        .glassCard()
    }
}
