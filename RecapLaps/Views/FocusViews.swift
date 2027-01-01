import SwiftUI

// The meeting's project and what's still open on it, on the live screen (0.9.2). Nothing here stops the recording.

/// Under the top row: what the meeting is about and what goes with briefs. With no project yet, a row of quick
/// choices; after the first brief, a suggestion; then the "Using: …" line, tap to change.
struct FocusBar: View {
    @ObservedObject var session: MeetingSession
    @EnvironmentObject private var store: MeetingStore
    @State private var skipped = false
    @State private var showOpen = false
    var showsStillOpen = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let s = session.suggestedProject {
                HStack(spacing: 8) {
                    Text("About \(s)?").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Button("Use this") { session.setProject(s) }.buttonStyle(SmallButtonStyle(primary: true))
                    Menu { choices } label: { Text("Change").font(Theme.caption.weight(.semibold)) }
                        .frame(minHeight: 44)
                    Button { session.dismissSuggestion() } label: { Image(systemName: "xmark") }
                        .frame(width: 44, height: 44).accessibilityLabel("Not now")
                }
            } else if session.focusProject == nil && !session.coversAll && !skipped {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WHAT'S THIS ABOUT?").sectionLabel()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(MeetingFocus.choices(projects: store.projects, meetings: store.keptMeetings), id: \.self) { c in
                                Button(c) { session.setProject(c) }.buttonStyle(SmallButtonStyle(primary: false))
                            }
                            Button(MeetingFocus.allProjects) { session.setProject(MeetingFocus.allProjects) }.buttonStyle(SmallButtonStyle(primary: false))
                            Button("Skip") { skipped = true }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Menu {
                        Section(session.focusProject.map { "About \($0)" } ?? (session.coversAll ? MeetingFocus.allProjects : "No project")) { choices }
                        Section("Goes with briefs") {
                            ForEach(MeetingFocus.Part.allCases) { p in
                                Toggle(Self.label(p), isOn: Binding(
                                    get: { !session.contextOff.contains(p) },
                                    set: { on in if on { session.contextOff.remove(p) } else { session.contextOff.insert(p) } }))
                            }
                        }
                    } label: {
                        Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityLabel(line + ". Change what goes with briefs")
                    if showsStillOpen, session.focusProject != nil || !session.stillOpen.isEmpty {
                        let n = session.stillOpen.filter { !session.isAnswered($0) }.count
                        Button { showOpen = true } label: { Text("Still open · \(n)") }
                            .buttonStyle(SmallButtonStyle(primary: n > 0))
                            .accessibilityHint("Opens what's still open on the project. Recording carries on.")
                    }
                }
            }
        }
        .sheet(isPresented: $showOpen) {
            NavigationStack {
                ScrollView { StillOpenList(session: session).padding(16) }
                    .screenBackground()
                    .navigationTitle(session.focusProject.map { "Still open · \($0)" } ?? "Still open")
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showOpen = false } } }
            }
            .environmentObject(store)
            .sheetStyle()
        }
    }

    private var line: String {
        let l = session.contextLine
        let p = session.focusProject.map { "\($0) · " } ?? (session.coversAll ? "\(MeetingFocus.allProjects) · " : "")
        return p + (l.isEmpty ? "Recent meetings go with briefs" : l)
    }

    @ViewBuilder private var choices: some View {
        ForEach(MeetingFocus.choices(projects: store.projects, meetings: store.keptMeetings), id: \.self) { c in
            Button(c) { session.setProject(c) }
        }
        Button(MeetingFocus.allProjects) { session.setProject(MeetingFocus.allProjects) }
        if session.meeting.project != nil || session.coversAll { Button("No project") { session.setProject(nil) } }
    }

    static func label(_ p: MeetingFocus.Part) -> String {
        switch p {
        case .series: return "Earlier meetings like this"
        case .status: return "The project's status page"
        case .actions: return "Open actions"
        case .jira: return "Jira items"
        }
    }
}

/// What the meeting is about and what goes with its briefs, as plain choices (0.68): the page behind Project in the •••.
struct FocusPage: View {
    @ObservedObject var session: MeetingSession
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let now = session.focusProject, any = MeetingFocus.choices(projects: store.projects, meetings: store.keptMeetings)
        // Only projects with a page, not the names of regular meetings, once there are any.
        let pages = Set(store.projects.map { MeetingLibrary.key($0.name) }), named = any.filter { pages.contains(MeetingLibrary.key($0)) }, all = named.isEmpty ? any : named
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("PROJECT").padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                FlowButtons {
                    ForEach((now.map { n in all.contains(n) ? [] : [n] } ?? []) + all, id: \.self) { c in
                        Button { session.setProject(c) } label: { HStack(spacing: 6) { if c == now { Image(systemName: "checkmark").accessibilityHidden(true) }; Text(c) } }
                            .buttonStyle(SmallButtonStyle(primary: c == now)).accessibilityAddTraits(c == now ? .isSelected : [])
                    }
                    Button { session.setProject(MeetingFocus.allProjects) } label: { HStack(spacing: 6) { if session.coversAll { Image(systemName: "checkmark").accessibilityHidden(true) }; Text(MeetingFocus.allProjects) } }
                        .buttonStyle(SmallButtonStyle(primary: session.coversAll)).accessibilityAddTraits(session.coversAll ? .isSelected : []).accessibilityHint("Remembered for meetings with this name")
                    if session.meeting.project != nil || session.coversAll { Button("No project") { session.setProject(nil) }.buttonStyle(SmallButtonStyle(primary: false)) }
                }
                PicLabel("GOES WITH YOUR BRIEFS").padding(.top, 20).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
                ForEach(MeetingFocus.Part.allCases) { p in part(p) }
                if !session.contextLine.isEmpty { Text(session.contextLine).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 10) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func part(_ p: MeetingFocus.Part) -> some View {
        let on = !session.contextOff.contains(p)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(FocusBar.label(p)).font(Theme.Pic.text).foregroundStyle(on ? Theme.ink : Theme.inkSecondary)
                if !on { Text("Left out of this meeting").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button(on ? "Leave out" : "Put back") { if on { session.contextOff.insert(p) } else { session.contextOff.remove(p) } }
                .buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel((on ? "Leave out " : "Put back ") + FocusBar.label(p))
        }
        .padding(.vertical, 8).frame(minHeight: 48)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

/// The project's open questions, report gaps and others' open actions. Answered ones (by a brief or a tap) move to
/// the bottom; Ask it puts the question in the notes so the next brief listens for the answer.
struct StillOpenList: View {
    @ObservedObject var session: MeetingSession

    var body: some View {
        let all = session.stillOpen
        let open = all.filter { !session.isAnswered($0) }
        let done = all.filter { session.isAnswered($0) }
        VStack(alignment: .leading, spacing: 10) {
            if session.focusProject == nil {
                Text("Choose what this meeting is about to see what's still open on it.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            } else if all.isEmpty {
                Text("Nothing open on \(session.focusProject ?? "this project") from earlier meetings.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            ForEach(open) { row($0, answered: false) }
            if !done.isEmpty {
                Text("ANSWERED IN THIS MEETING").sectionLabel().padding(.top, 6)
                ForEach(done) { row($0, answered: true) }
            }
        }
    }

    private func row(_ i: MeetingFocus.OpenItem, answered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kindWords(i)).sectionLabel()
            Text(i.text).font(Theme.callout).foregroundStyle(answered ? Theme.inkSecondary : Theme.ink)
                .strikethrough(answered, color: Theme.accentText)
            FlowButtons {
                Button(answered ? "Not answered" : "Answered") { session.setAnswered(i, !answered) }
                    .buttonStyle(SmallButtonStyle(primary: false))
                if !answered, i.kind != .action {
                    Button("Ask it") {
                        session.addNote("Ask: " + i.text)
                        Platform.announce("Added to your notes")
                    }
                    .buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func kindWords(_ i: MeetingFocus.OpenItem) -> String {
        let since = i.since.map { " · SINCE " + $0.formatted(.dateTime.month(.abbreviated).day()).uppercased() } ?? ""
        switch i.kind {
        case .question: return "OPEN QUESTION" + since
        case .saved: return "SAVED TO RAISE" + since
        case .gap: return "THE REPORT CAN'T SAY YET"
        case .action: return "WAITING ON \((i.who ?? "SOMEONE").uppercased())" + since
        }
    }
}

/// Faces for who's talking (0.9.2): tap when it matters, such as when someone takes something on. Goes with the next
/// brief, so the summary can set the right owner.
struct SpeakerRow: View {
    let names: [String]
    let selected: [String]
    /// A page of its own: everyone, found by typing, and a name nobody has typed before (0.73).
    var all = false
    let tap: (String) -> Void
    @State private var typed = ""
    @State private var choosing = false

    var body: some View {
        if all { everyone } else { row }
    }

    private var everyone: some View {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = t.isEmpty ? selected + names.filter { !selected.contains($0) }.prefix(12) : names.filter { $0.localizedCaseInsensitiveContains(t) }
        return VStack(alignment: .leading, spacing: 12) {
            TextField("Type a name", text: $typed).textFieldStyle(.plain).font(Theme.Pic.text).foregroundStyle(Theme.ink).autocorrectionDisabled().padding(.horizontal, 14).frame(minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                .onSubmit { if let n = found.first ?? (t.isEmpty ? nil : t) { tap(n); typed = "" } }
            FlowButtons {
                ForEach(found, id: \.self) { n in
                    let on = selected.contains(n)
                    Button { tap(n); typed = "" } label: { HStack(spacing: 6) { if on { Image(systemName: "checkmark").accessibilityHidden(true) }; Text(TeamName.owner(n)) } }
                        .buttonStyle(SmallButtonStyle(primary: on)).accessibilityLabel(n).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint("Marks \(n) as talking, for the next brief")
                }
                if !t.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { Button("Use \u{201C}\(t)\u{201D}") { tap(t); typed = "" }.buttonStyle(SmallButtonStyle(primary: found.isEmpty)) }
            }
            if t.isEmpty, names.count > 12 { Text("Type to find anyone else.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var row: some View {
        if !names.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("TALKING").sectionLabel()
                    ForEach(selected + names.filter { !selected.contains($0) }.prefix(8), id: \.self) { n in
                        let on = selected.contains(n)
                        Button { tap(n) } label: {
                            HStack(spacing: 6) {
                                Text(initials(n)).font(Theme.caption2.weight(.bold))
                                    .foregroundStyle(on ? Theme.onAccent : Theme.accentText)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(on ? Theme.accent : Theme.surfaceRaised))
                                    .photo(of: n, side: 26)
                                Text(n.split(separator: " ").first.map(String.init) ?? n).font(Theme.caption)
                                    .foregroundStyle(Theme.ink)
                            }
                            .padding(.trailing, 6)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(n)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityHint("Marks \(n) as talking, for the next brief")
                    }
                    Button("Someone else") { choosing = true }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        .popover(isPresented: $choosing) { SpeakerRow(names: names, selected: selected, all: true, tap: { tap($0); choosing = false }).padding(18).frame(width: 360) }
                }
            }
        }
    }

    private func initials(_ n: String) -> String {
        n.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }
}
