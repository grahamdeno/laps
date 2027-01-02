import SwiftUI
import UniformTypeIdentifiers

/// A meeting as a Markdown document, for Send to Claude and Files.
struct MeetingDocument: Transferable {
    let meeting: Meeting
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { doc in
            Data(MeetingExport.markdown(doc.meeting).utf8)
        }
        .suggestedFileName("Jonas meeting.md")
    }
}

/// The words a search matched, for the meeting it opens (0.33). Used once.
@MainActor enum LookedFor { static var words: [UUID: String] = [:] }

struct MeetingDetailView: View {
    let meetingID: UUID
    /// Beside the list on iPad and Mac (0.55): its buttons are on the page, and it can open as its own.
    var beside = false
    var expand: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var summarizing = false
    @State private var discussing = false
    /// What the user said was wrong, on its way to a conversation that suggests what to change (0.18).
    @State private var fixing: String?
    @State private var showRename = false
    @State private var showUsage = false
    @State private var nameText = ""
    @State private var summaryError: String?
    @State private var openTopic: TopicRef?
    /// The parts of the record that are open.
    @State private var openParts: Set<String> = []
    /// Everything it changed, one project at a time.
    @State private var closer = false
    @State private var looked: String?
    @Environment(\.pageTop) private var pageTop
    @Environment(\.showsDetails) private var details
    @State private var confirmProject: ConfirmRef?
    private struct ConfirmRef: Identifiable { let name: String; var id: String { name } }

    var body: some View {
        Group {
            if let m = store.meeting(meetingID), m.isOwn {
                ScrollView { actionsSection(m).padding() }.navigationTitle("")
            } else if let m = store.meeting(meetingID) {
                TalkScroll { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        if beside {
                            HStack(spacing: 4) {
                                Spacer(minLength: 0)
                                tools(m).labelStyle(.iconOnly)
                                Button(action: expand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.accessibilityLabel("Open it as its own page").help("Open it as its own page")
                            }
                            .buttonStyle(BesideTool()).padding(.bottom, -8)
                        }
                        if details || m.isDeleted { if details { DetailsHead() }; header(m) }
                        if m.given != nil, !m.isDeleted { GivenTogether(meeting: m) }
                        let names = (m.voices ?? []).filter(\.isNamed).map(\.label)
                        if details, !names.isEmpty { MeetingFaces(names: names) }
                        if let looked { said(looked, m) }
                        if !m.isDeleted { VoicesRow(meeting: m) }
                        if let t = store.teamQuestion(m) { TeamQuestionCard(meeting: m, team: t) }
                        if !m.isDeleted { WrapCard(meeting: m) }
                        if m.summary == nil || m.isDeleted { summarySection(m) } else if details || store.waitsForYes(m) {
                            MeetingChanged(meeting: m) { closer = true }
                            if !details { PageMoveView(move: store.move(untaken: m)) }
                        } else { PageMoveView(move: store.move(past: m)) }
                        if details || m.isDeleted { record(m) } else { ShowDetails { AskAnywhere.shared.go = .details(.meeting(m.id)) } }
                    }
                    .padding().frame(maxWidth: details ? .infinity : 760, alignment: .leading).frame(maxWidth: .infinity)
                }
                .toolbar { if !beside { ToolbarItemGroup(placement: .primaryAction) { tools(m) } } }
                // Ask about this meeting, as a discussion (0.8.5).
                .onAppear { if let w = LookedFor.words.removeValue(forKey: m.id) { looked = w } }
                .navigationDestination(isPresented: $discussing) { DiscussionView(scope: .meeting(m.id)) }
                .navigationDestination(isPresented: Binding(get: { fixing != nil }, set: { if !$0 { fixing = nil } })) { DiscussionView(start: fixing ?? "", scope: .meeting(m.id)) }
                .sheet(isPresented: $showUsage) { NavigationStack { MeetingUsagePage(id: meetingID).environmentObject(store).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showUsage = false } } } } }
                .onAppear { if Demo.isOn, Demo.screen == "p-usage-meeting" { showUsage = true } }
                .alert("Meeting name", isPresented: $showRename) {
                    TextField("Meeting name", text: $nameText)
                    Button("Save") { store.rename(m.id, to: nameText) }
                    Button("Cancel", role: .cancel) {}
                }
            } else {
                Text("This meeting is no longer here.").foregroundStyle(Theme.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: closer) { _, on in if on { closer = false; Give.shared.checking = .init(id: meetingID) } }
        .sheet(item: $confirmProject) { ref in
            StatusConfirmView(name: ref.name).environmentObject(store).sheetStyle()
        }
        .screenBackground()
        .inlineTitle()
    }

    /// What the meeting left behind, each part folded under one line (0.63): the page starts with what it changed.
    @ViewBuilder private func record(_ m: Meeting) -> some View {
        let r = m.record, acts = (m.actions ?? []).filter { !$0.isDismissed }, yours = MeetingLine.yours(m), open = (r?.openQuestions.count ?? 0) + (r?.risks.count ?? 0)
        Text("The record").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).padding(.top, 26)
        VStack(alignment: .leading, spacing: 0) {
            if m.summary != nil, !m.isDeleted { fold("summary", "The summary", "The whole of it, in order") { summarySection(m) } }
            if let r, !r.decisions.isEmpty { fold("decided", "Decided", "\(r.decisions.count)") { recordSection(r, only: ["DECISIONS"]) } }
            if !acts.isEmpty { fold("who", "Who does what", "\(acts.count)" + (yours == 0 ? "" : yours == 1 ? ", 1 is yours" : ", \(yours) are yours")) { actionsSection(m) } }
            if let r, open > 0 { fold("open", "Still open", "\(open)") { recordSection(r, only: ["OPEN QUESTIONS", "RISKS"]) } }
            if SaidCard.has(m) || !m.laps.isEmpty || !m.rebriefs.isEmpty {
                fold("said", "What was said", m.laps.isEmpty ? "All of it" : "All of it, with every brief") {
                    if SaidCard.has(m) { SaidCard(meeting: m) }
                    if !m.laps.isEmpty || !m.rebriefs.isEmpty { thread(m) }
                }
            }
            fold("more", "Everything else", "Topics, what you asked, Jira, photos, files and who came") {
                if let items = m.items, !items.isEmpty, !m.isDeleted {
                    // The note for each item it went through (0.53).
                    PageLink { ItemNotesView(meetingID: m.id).screenBackground().inlineTitle().roomForBar() } label: {
                        PicRow(title: items.count == 1 ? "Notes for 1 item" : "Notes for \(items.count) items", detail: { let n = items.filter { $0.note == nil && $0.talked != nil }.count; return !items.contains { $0.note != nil || $0.talked != nil } ? "None was talked about" : n == 0 ? "Ready to paste or email" : "\(n) still to write" }()) { Pic(.check, 22) } end: {
                            Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .glassCard().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                statusRows(m)
                topicsSection(m)
                asksSection(m)
                JiraMeetingCheck(meeting: m)
                photosSection(m)
                MeetingFilesSection(meeting: m)
                if let r { recordSection(r, attendees: m.attendees ?? [], agenda: m.agenda, only: ["PROJECTS", "INVITED", "FROM THE INVITE"]) }
            }
        }
    }

    private func fold<V: View>(_ key: String, _ title: String, _ under: String, @ViewBuilder _ inside: () -> V) -> some View {
        let on = openParts.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.easeOut(duration: 0.2)) { if on { openParts.remove(key) } else { openParts.insert(key) } } } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).rotationEffect(.degrees(on ? 90 : 0)).padding(.top, 4).accessibilityHidden(true)
                }
                .padding(.vertical, 9).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(on ? "Open" : "Folded")
            if on { inside() }
        }
        .padding(.bottom, on ? 14 : 0)
    }

    /// Share, discuss, and everything else a meeting can do: in the bar, or on the page beside the list.
    @ViewBuilder private func tools(_ m: Meeting) -> some View {
        ShareLink(item: MeetingDocument(meeting: m),
                  preview: SharePreview(m.title)) {
            Label("Share the record", systemImage: "square.and.arrow.up")
        }
        Button { discussing = true } label: { Label("Discuss this meeting", systemImage: "bubble.left.and.bubble.right") }
        Menu {
            Button { nameText = m.title; showRename = true } label: {
                Label("Rename", systemImage: "character.cursor.ibeam")
            }
            ShareLink(item: MeetingExport.text(m)) { Label("Share as text", systemImage: "text.quote") }
            if let earlier = m.earlierSummaries, !earlier.isEmpty {
                // Put back a summary from before it was written again (0.8.3).
                Menu {
                    ForEach(earlier.reversed()) { v in
                        Button("Replaced \(v.writtenBefore.formatted(date: .abbreviated, time: .shortened))") {
                            let current = m
                            store.restoreSummary(meetingID: m.id, version: v.id)
                            UndoCenter.shared.record("Put back an earlier summary") { [store] in store.save(current) }
                        }
                    }
                } label: { Label("Earlier summaries", systemImage: "clock.arrow.circlepath") }
            }
            if m.summary != nil, !m.laps.isEmpty {
                // A summary that came back short or wrong can be written again (0.8.1).
                Button {
                    summarizing = true
                    summaryError = nil
                    Task {
                        summaryError = await Summarizer.summarize(meetingID: meetingID, store: store)
                        summarizing = false
                    }
                } label: { Label("Write the summary again", systemImage: "arrow.clockwise") }
                .disabled(summarizing)
            }
            Button { showUsage = true } label: { Label("What it used", systemImage: "chart.bar") }
            if GoogleDrive.shared.connected {
                Button {
                    Task { await GoogleDrive.shared.save(m, glossary: store.glossary, followUps: GoogleDrive.followUps(m, store.discussions)) }
                } label: { Label("Save to Google Drive", systemImage: "externaldrive.badge.icloud") }
            }
            if m.isDeleted {
                Button { store.restore(m.id) } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
            } else {
                Button { store.setArchived(m.id, !m.isArchived) } label: {
                    Label(m.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox")
                }
                Button(role: .destructive) {
                    store.softDelete(m.id)
                    if beside { UndoCenter.shared.record("Deleted \(m.title)") { [store] in store.restore(m.id) } } else { dismiss() }
                } label: { Label("Delete", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
    }

    private func header(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(MeetingRow.detailLine(m)).sectionLabel()
            // On iPhone its name is under the picture; Rename is in the menu.
            if pageTop?.big != true { Button { nameText = m.title; showRename = true } label: {
                Text(store.toYou(m.title)).font(Theme.title()).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Renames the meeting.") }
            let projects = MeetingLibrary.projects(of: m)
            if !projects.isEmpty || (m.summary != nil && !store.products.isEmpty) {
                // The AI works out the projects from what was said; the user can change them here (0.13).
                Menu {
                    Section(m.given == nil ? "This meeting is about" : "This is for") {
                        ForEach(store.products) { p in
                            let on = projects.contains { p.matches($0) }
                            Button { store.linkMeeting(m.id, to: p.name, !on) } label: {
                                if on { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                            }
                            .disabled(!on && projects.count >= (m.given == nil ? 3 : 8))
                        }
                    }
                    if !store.knowHow.areas.isEmpty {
                        Section("Or it's for a whole team") {
                            ForEach(store.knowHow.areas) { a in
                                let on = MeetingLibrary.key(m.project ?? "") == MeetingLibrary.key(a.name)
                                Button { store.linkMeeting(m.id, to: a.name, !on) } label: { if on { Label(a.name, systemImage: "checkmark") } else { Text(a.name) } }
                            }
                        }
                    }
                } label: {
                    // Wraps onto more lines; a single row squeezed long names into one letter per line (0.8.2).
                    FlowLayout(spacing: 6) {
                        ForEach(projects.isEmpty ? ["Choose its projects"] : projects, id: \.self) { p in chip(p) }
                        Image(systemName: "pencil").font(Theme.caption).foregroundStyle(Theme.accentText).padding(.vertical, 6)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.products.isEmpty || m.summary == nil || m.isDeleted)
                .accessibilityLabel(projects.isEmpty ? "Choose its projects" : "Projects: \(projects.joined(separator: ", ")). Change")
            }
            if m.isDeleted {
                Text("In Recently Deleted. Removed for good 30 days after deleting.")
                    .font(Theme.caption).foregroundStyle(Theme.warning)
            }
        }
    }

    /// Where the words looked for were said, and what was said around them.
    @ViewBuilder private func said(_ words: String, _ m: Meeting) -> some View {
        let w = HeardContext.window(m, heard: words, before: 2, after: 3)
        if w.found {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    PicLabel("WHAT YOU LOOKED FOR")
                    Spacer()
                    Button { looked = nil } label: { Image(systemName: "xmark").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).padding(-10).accessibilityLabel("Close")
                }
                ForEach(w.lines) { l in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.at.formatted(date: .omitted, time: .shortened) + (l.speakers.isEmpty ? "" : ", " + l.speakers.joined(separator: ", "))).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        ReadingText(l.text, .body, color: l.isHeard ? Theme.ink : Theme.inkSecondary)
                    }
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { if l.isHeard { Rectangle().fill(Theme.line).frame(width: 3) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .glassCard()
        }
    }

    private static func paragraphs(_ sections: [(String, [String])]) -> [ReadingPart] {
        var out: [ReadingPart] = []
        for (title, items) in sections {
            out.append(.label(title, before: out.isEmpty ? 0 : 12))
            for i in items { out.append(ReadingPart(i, before: 4)) }
        }
        return out
    }

    private func chip(_ p: String) -> some View {
        Text(p).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Theme.line.opacity(0.16)))
    }

    @ViewBuilder
    private func summarySection(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SUMMARY").sectionLabel()
            if let s = m.summary {
                ReadingText(BriefCard.markdown(s.replacingOccurrences(of: "(?m)^[-*]\\s+", with: "\u{2022} ", options: .regularExpression)))
                if !m.isDeleted { ThumbBar(kind: "summary", target: m.id.uuidString, text: s, project: MeetingLibrary.projects(of: m).first, meetingID: m.id, fix: { fixing = $0 }) }
                if summarizing {
                    HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text("Writing it again…").foregroundStyle(Theme.inkSecondary) }
                } else if let summaryError {
                    Label(summaryError, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                }
            } else if summarizing {
                HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text("Writing the summary…").foregroundStyle(Theme.inkSecondary) }
            } else {
                Text(m.endedAt == nil
                     ? "This meeting didn't end normally, so it has no summary yet."
                     : "No summary yet. It may still be on its way.")
                    .foregroundStyle(Theme.inkSecondary)
                if let summaryError {
                    Label(summaryError, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                }
                Button("Write the summary") {
                    summarizing = true
                    summaryError = nil
                    Task {
                        if var latest = store.meeting(meetingID), latest.endedAt == nil {
                            latest.endedAt = latest.laps.last?.endedAt ?? latest.startedAt
                            store.save(latest)
                        }
                        summaryError = await Summarizer.summarize(meetingID: meetingID, store: store)
                        summarizing = false
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(m.laps.isEmpty)
            }
        }
        .glassCard()
    }

    /// "Update ORION status · 3 to confirm": the changes this meeting made to a project's status (0.8).
    @ViewBuilder
    private func statusRows(_ m: Meeting) -> some View {
        let pending = store.projects.compactMap { p -> (String, Int)? in
            let n = p.proposals.filter { $0.meetingID == m.id }.count
            return n > 0 ? (p.name, n) : nil
        }
        ForEach(pending, id: \.0) { name, n in
            Button { confirmProject = ConfirmRef(name: name) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.bar.doc.horizontal")
                    // Two lines, so a long project name never squeezes the count (0.8.2).
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Update \(name) status").font(Theme.callout.weight(.semibold))
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Text(n == 1 ? "1 change to confirm" : "\(n) changes to confirm").font(Theme.caption)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(Theme.caption)
                }
                .padding(.vertical, 8)
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                .platinumRail(cornerRadius: Theme.Radius.control)
            }
            .buttonStyle(.plain)
        }
    }

    private func actionsSection(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ACTION ITEMS").sectionLabel()
            ForEach((m.actions ?? []).filter { !$0.isDismissed }) { a in
                ActionRow(item: a, meeting: m)
            }
        }
        .glassCard()
    }

    /// Decisions, open questions, risks, projects and who was invited.
    @ViewBuilder
    private func recordSection(_ r: MeetingRecord, attendees: [String] = [], agenda: String? = nil, only: Set<String>) -> some View {
        let parts: [(String, [String])] = [("DECISIONS", r.decisions), ("OPEN QUESTIONS", r.openQuestions), ("RISKS", r.risks),
                                           ("PROJECTS", r.projects.isEmpty ? [] : [r.projects.joined(separator: ", ")]),
                                           ("INVITED", attendees.isEmpty ? [] : [attendees.joined(separator: ", ")]),
                                           ("FROM THE INVITE", agenda.map { [$0] } ?? [])]
        let shown = parts.filter { !$0.1.isEmpty && only.contains($0.0) }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ReadingDoc(Self.paragraphs(shown))
            }
            .glassCard()
        }
    }

    /// One row per topic with what's on it; tapping opens the topic's thread (0.5).
    @ViewBuilder
    private func topicsSection(_ m: Meeting) -> some View {
        let topics = MeetingTopics.topicsSoFar(m)
        if !topics.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("TOPICS IN THIS MEETING").sectionLabel()
                ForEach(topics, id: \.self) { t in
                    Button { openTopic = TopicRef(name: t) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(MeetingLibrary.topicLine(m, topic: t)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .padding(12)
                        .frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows everything said on this topic.")
                }
            }
            .sheet(item: $openTopic) { t in TopicThreadView(meeting: m, topic: t.name).sheetStyle() }
        }
    }

    @ViewBuilder
    private func asksSection(_ m: Meeting) -> some View {
        let asks = (m.liveAsks ?? []).filter { $0.answer != nil }
        if !asks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("YOU ASKED").sectionLabel()
                ForEach(asks) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.question).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        ReadingText(a.answer?.what ?? "", color: Theme.inkSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.line.opacity(0.08)))
                    .accessibilityElement(children: .combine)
                    if let c = a.changes, !c.isEmpty { ChatChangeCards(changes: c, keep: store.keepChange) }
                }
            }
        }
    }

    @ViewBuilder
    private func photosSection(_ m: Meeting) -> some View {
        let photos = MeetingTopics.photos(m)
        if !photos.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("PHOTOS AND SKETCHES").sectionLabel()
                ForEach(photos) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        PhotoThumb(id: p.id)
                        Text(p.label + (p.about.map { ": \($0)" } ?? "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                }
            }
        }
    }

    private func thread(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(m.laps) { lap in
                LapDivider(text: "\(LiveMeetingView.clock(lap.endedAt)) · BRIEF \(lap.number)")
                BriefCard(title: "BRIEF",
                          subtitle: nil,
                          brief: lap.brief,
                          data: lap.briefData,
                          error: lap.brief == nil ? (lap.briefError ?? "No brief.") : nil,
                          pieces: lap.threadPieces,
                          notes: lap.notes ?? [],
                          speakers: lap.speakers ?? [],
                          isWorking: false,
                          people: store.people,
                          onTag: { store.tagSpeakers(meetingID: m.id, lapID: lap.id, speakers: $0) },
                          thumbs: ThumbBar(kind: "brief", target: lap.id.uuidString, text: lap.brief ?? "", project: MeetingLibrary.projects(of: m).first, meetingID: m.id, fix: { fixing = $0 }))
            }
            ForEach(m.rebriefs.filter { $0.text != nil }) { r in
                BriefCard(title: "RE-BRIEF", subtitle: r.label.uppercased(), brief: r.text, data: r.briefData, error: nil, isWorking: false,
                          thumbs: ThumbBar(kind: "brief", target: r.id.uuidString, text: r.text ?? "", project: MeetingLibrary.projects(of: m).first, meetingID: m.id, fix: { fixing = $0 }))
            }
        }
    }
}

/// A checkbox row for an action item.
extension MeetingRow {
    static func detailLine(_ m: Meeting) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d · h:mm a"
        let n = m.laps.count + m.rebriefs.count + (m.liveAsks ?? []).count
        return "\(f.string(from: m.startedAt).uppercased()) · \(n == 1 ? "1 BRIEF" : "\(n) BRIEFS")"
    }
}

/// Files added during the meeting (0.9.2): open or share each one. Kept beside the meetings, on every device with sync on.
struct MeetingFilesSection: View {
    let meeting: Meeting

    var body: some View {
        if let files = meeting.files, !files.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("FILES").sectionLabel()
                ForEach(files) { f in
                    HStack {
                        Image(systemName: f.kind == .pdf ? "doc.richtext" : "doc.plaintext").foregroundStyle(Theme.accentText)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.name).font(Theme.callout).foregroundStyle(Theme.ink)
                            Text(f.addedAt.formatted(date: .omitted, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        if let url = FileStore.namedCopy(f.id, ext: f.ext, name: f.name) {
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                                .frame(width: 44, height: 44)
                                .accessibilityLabel("Open or share \(f.name)")
                        } else {
                            Text("Not on this device yet").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                .onAppear { _ = FileStore.data(f.id, ext: f.ext) }
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .glassCard()
        }
    }
}

/// A meeting's buttons on its page beside the list.
struct BesideTool: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.icon).foregroundStyle(Theme.link).frame(width: 44, height: 44).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.5 : 1)
    }
}
