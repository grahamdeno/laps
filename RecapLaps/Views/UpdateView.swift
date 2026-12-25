import SwiftUI

extension MeetingStore {
    /// An update goes to other people, so the user's own work is under their name when it's set in Settings.
    var updateName: String { let n = AppSettings.userName.trimmingCharacters(in: .whitespaces); return n.isEmpty ? "You" : n }

    /// Actions for the morning and evening updates: open ones in their order, and those done since `from` on this device.
    func updateActions(since from: Date) -> [DailyUpdate.Action] {
        let r = RankedActions(store: self, mineOnly: false)
        let done = DoneLog.since(from)
        func make(_ a: ActionItem, _ m: Meeting) -> DailyUpdate.Action {
            DailyUpdate.Action(text: a.text, owner: a.mine == true ? updateName : (a.owner ?? "").trimmingCharacters(in: .whitespaces),
                               due: ActionDue.date(from: a.due, meetingDate: m.startedAt), done: a.done, projects: a.projects(in: m))
        }
        let finished = keptMeetings.flatMap { m in (m.actions ?? []).filter { $0.done && done.contains($0.id) }.map { make($0, m) } }
        return finished + r.list.compactMap { r.rows[$0] }.map { make($0.item, $0.meeting) }
    }
}

/// An update to send (0.12): morning, evening, weekly, for leaders or in one line. Written on the device from what's stored; a line
/// nobody has confirmed says so.
struct UpdateView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var kind: DailyUpdate.Kind
    @AppStorage("updateByPerson") private var byPerson = false
    @AppStorage("reportLeftOut") private var leftOutRaw = ""
    @State private var editing = false
    @State private var text = ""
    @State private var copied = false

    init(kind: DailyUpdate.Kind? = nil) {
        let hour = Calendar.current.component(.hour, from: Date())
        _kind = State(initialValue: kind ?? (hour < 13 ? .morning : .evening))
    }

    private var leftOut: Set<String> { Set(leftOutRaw.split(separator: "\n").map(String.init)) }
    private var pages: [ProjectStatus] { store.projects.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    private var chosen: [ProjectStatus] { pages.filter { !leftOut.contains(MeetingLibrary.key($0.name)) } }

    private var parts: [DailyUpdate.Part] {
        let list = store.updateActions(since: DailyUpdate.start(kind, now: Date()))
        if byPerson {
            let some = leftOut.isEmpty ? list : list.filter { a in !a.projects.contains { p in leftOut.contains(MeetingLibrary.key(store.project(named: p)?.name ?? p)) } }
            return DailyUpdate.byPerson(kind, actions: some, me: store.updateName)
        }
        return DailyUpdate.byProject(kind, pages: chosen, actions: list)
    }

    private var written: String {
        kind.isDaily ? DailyUpdate.text(kind, parts: parts)
            : DeskReportsView.compose(chosen, format: kind.format, signals: { store.statusSignals($0) })
    }

    var body: some View {
        let now = editing ? text : written
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle("Update")
                Picker("Kind", selection: $kind) { ForEach(DailyUpdate.Kind.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                HStack(spacing: 8) {
                    if kind.isDaily {
                        Picker("By", selection: $byPerson) { Text("By project").tag(false); Text("By person").tag(true) }
                            .pickerStyle(.segmented).frame(maxWidth: 260)
                    }
                    Menu {
                        ForEach(pages) { p in
                            Toggle(p.name, isOn: Binding(get: { !leftOut.contains(MeetingLibrary.key(p.name)) }, set: { on in
                                var s = leftOut
                                if on { s.remove(MeetingLibrary.key(p.name)) } else { s.insert(MeetingLibrary.key(p.name)) }
                                leftOutRaw = s.sorted().joined(separator: "\n")
                            }))
                        }
                    } label: {
                        Text(chosen.count == pages.count ? "Every project" : "\(chosen.count) of \(pages.count) projects")
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                    Spacer(minLength: 0)
                }
                if editing {
                    TextEditor(text: $text).font(Theme.body).scrollContentBackground(.hidden).frame(minHeight: 320).padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                        .accessibilityLabel("The update, in your words")
                } else if kind.isDaily { daily } else {
                    Text(written.isEmpty ? "No project to report on yet." : written).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled).glassCard()
                    let gaps = chosen.flatMap { p in p.openGaps.map { "\(p.name): \($0)" } }
                    if !gaps.isEmpty {
                        DeskCard(title: "CAN'T SAY YET · \(gaps.count)") { ForEach(gaps.prefix(6), id: \.self) { Text($0).font(Theme.caption).foregroundStyle(Theme.ink) } }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button(editing ? "Start over" : "Change words") {
                    if editing { editing = false } else { text = written; editing = true }
                }
                .buttonStyle(SmallButtonStyle(primary: false))
                Spacer(minLength: 0)
                ShareLink(item: now) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }.accessibilityLabel("Share")
                Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = now; copied = true; Platform.announce("Copied") }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(Theme.surface)
        }
        .screenBackground()
        .deskPageTitle("Update")
        .onChange(of: now) { _, _ in copied = false }
        // Another kind is another update: words changed for one don't carry over.
        .onChange(of: kind) { _, _ in editing = false }
    }

    @ViewBuilder private var daily: some View {
        let all = parts
        if all.isEmpty { Text(byPerson ? "No open actions to report." : "No project to report on yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        ForEach(all) { p in
            DeskCard {
                Text(p.name).font(Theme.heading()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if p.rows.isEmpty { Text("Nothing heard").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                ForEach(DailyUpdate.Row.Head.allCases, id: \.self) { h in
                    let rows = p.rows.filter { $0.head == h }
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(h.rawValue).font(Theme.caption.weight(.semibold)).foregroundStyle(h == .blocked ? Theme.warning : Theme.accentText)
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                                (Text(r.text).foregroundColor(Theme.ink) + Text(r.confirmed ? "" : "  not confirmed").foregroundColor(Theme.warning))
                                    .font(Theme.callout).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        Text("From your meetings and what you ticked off on this \(Platform.deviceWord). Nothing is sent to write it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }
}
