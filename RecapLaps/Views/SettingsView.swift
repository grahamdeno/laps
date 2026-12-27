import SwiftUI
import AuthenticationServices
#if os(iOS)
import UIKit
#endif

/// Settings, scannable in one look: four short groups, each row showing its current value; details one tap deeper.
struct SettingsView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sync = CloudSync.shared

    @AppStorage("appearance") private var appearance = "dark"
    @State private var refresh = 0

    private var glossaryLine: String {
        let toCheck = store.termsWorthALook.count
        let n = store.glossary.count
        let terms = n == 1 ? "1 term" : "\(n) terms"
        return toCheck == 0 ? terms : "\(terms) · \(toCheck) worth a look"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Team knowledge") {
                    NavigationLink { GlossaryView().environmentObject(store) } label: {
                        row("Team glossary", glossaryLine)
                    }
                    NavigationLink { DriveSettings().environmentObject(store) } label: {
                        row("Your meetings in Claude", GoogleDrive.shared.connected && GoogleDrive.isOn ? "Saving to Google Drive" : "Off")
                    }
                    NavigationLink { PeopleView().environmentObject(store) } label: {
                        row("People", "Names, roles and addresses")
                    }
                    NavigationLink { LearnedView().environmentObject(store) } label: { row("What Jonas has learned", "Your rules, what you like and what changed") }
                    NavigationLink { RecentChangesView() } label: {
                        row("Recent changes", UndoCenter.shared.recent.isEmpty ? "None yet" : "\(UndoCenter.shared.recent.count) to undo")
                    }
                    NavigationLink { ProjectsSettings().environmentObject(store) } label: {
                        row("Projects", store.projects.count == 1 ? "1 status page" : "\(store.projects.count) status pages")
                    }
                }

                Section("Meetings") {
                    NavigationLink { RemindersSettings() } label: {
                        value("Reminders", CalendarReminders.isOn ? "\(CalendarReminders.leadMinutes) min before" : "Off")
                    }
                    NavigationLink { SyncSettings().environmentObject(store) } label: {
                        value("Sync with iCloud", sync.status == .on ? "On" : (CloudSync.isOn ? "Not available" : "Off"))
                    }
                    #if os(macOS)
                    NavigationLink { ListenSettings() } label: { value("Listen to", MacListenSource.current.label) }
                    #else
                    NavigationLink { ReadAloudSettings() } label: { value("Read briefs aloud", AppSettings.speakBriefs ? "Headphones" : "Off") }
                    #endif
                    NavigationLink { VoicesSettings() } label: { value("Voices", AppSettings.tellVoices ? "Who is talking" : "Off") }
                }

                Section("Briefs") {
                    NavigationLink { NameSettings() } label: {
                        value("Your name", AppSettings.userName.isEmpty ? "Not set" : AppSettings.userName)
                    }
                    NavigationLink { DetailPage(title: "Voice") { VoicePicker() } } label: {
                        value("Voice", VoiceList.chosen().map(VoiceList.label) ?? "Apple's voice")
                    }
                    NavigationLink { InviteSettings() } label: {
                        value("From the calendar invite", InviteSettings.line)
                    }
                    NavigationLink { KeySettings() } label: {
                        value("Claude key", Keychain.readAPIKey() != nil ? "Saved" : "Not set")
                    }
                    NavigationLink { FollowUpSettings().environmentObject(store) } label: { value("Follow-ups", FollowUps.isOn ? "Written for you" : "Off") }
                    NavigationLink { ActionSettings() } label: {
                        value("Action items", AppSettings.actionRule.isEmpty ? "Default" : "Your rule")
                    }
                    NavigationLink { ModelSettings() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent("Claude model") { Text(AppSettings.model.name).foregroundStyle(Theme.inkSecondary) }
                            if AppSettings.opusForSummaries && AppSettings.model != .deep {
                                Text("Opus writes summaries and answers Ask").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink { LookSettings() } label: {
                        value("Appearance", appearance == "system" ? "Match \(Platform.deviceWord)" : appearance.capitalized)
                    }
                    NavigationLink { NewFeaturesView().environmentObject(store) } label: { row("New features", store.work.paused ? "Paused" : "Turn each on or off, and see how it's doing") }
                    NavigationLink { DrumSettings() } label: { value("Drums", DrumSettings.line) }
                    NavigationLink { PrivacyNote() } label: { Text("What leaves this \(Platform.deviceWord)") }
                } footer: {
                    Text("Jonas \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            // Rows read their values when drawn; coming back from a detail page redraws them.
            .onAppear { refresh += 1 }
            .background { Text("\(refresh)").hidden().accessibilityHidden(true) }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .font(Theme.body)
            .navigationTitle("Settings")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary)
        }
        .padding(.vertical, 2)
    }

    private func value(_ title: String, _ detail: String) -> some View {
        LabeledContent(title) { Text(detail).foregroundStyle(Theme.inkSecondary) }
    }
}

// MARK: Detail pages

/// A detail page in Settings: a form on the app's background with a title.
private struct DetailPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        Form { content }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .font(Theme.body)
            .navigationTitle(title)
            .inlineTitle()
    }
}

/// Saves meetings as Google Docs in the user's Drive so Claude's Google Drive connector can find them on any device.
struct DriveSettings: View {
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var drive = GoogleDrive.shared
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var on = GoogleDrive.isOn
    @State private var transcripts = GoogleDrive.includeTranscripts
    @State private var workToo = GoogleDrive.includeWork
    @State private var savingPast = false
    @State private var savedCount: Int?

    var body: some View {
        DetailPage(title: "Your meetings in Claude") {
            Section {
                Text("Jonas saves each meeting as a Google Doc in a Jonas folder in your Google Drive. It also keeps one Doc per project, a list of everything open now and your people and glossary, and updates them as things change. Discussions and chats about an action are saved too. Then, in the Claude app, turn on the Google Drive connector, and Claude can look up your meetings in any chat, on any device. Nothing starts a chat by itself.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            if !GoogleDrive.isConfigured {
                Section { Text("Google Drive isn't set up in this build yet.").foregroundStyle(Theme.inkSecondary) }
            } else if !drive.connected {
                Section {
                    Button("Connect Google Drive") { Task { await connect() } }
                        .font(Theme.body.weight(.semibold))
                } footer: {
                    Text("Jonas asks only for the files it creates. It can't see anything else in your Drive.")
                }
            } else {
                Section {
                    Toggle("Save to Google Drive", isOn: $on)
                        .onChange(of: on) { _, v in
                            GoogleDrive.isOn = v
                            if v { Task { await drive.saveCurrent(store) } }
                        }
                    Toggle("Include full transcripts", isOn: $transcripts)
                        .onChange(of: transcripts) { _, v in GoogleDrive.includeTranscripts = v }
                    Toggle("Include the PI plan, jobs and maps", isOn: $workToo)
                        .onChange(of: workToo) { _, v in
                            GoogleDrive.includeWork = v
                            if v { Task { await drive.saveCurrent(store) } }
                        }
                } footer: {
                    Text("Project Docs hold the status and why, your position, milestones, risks with owners and scores, decisions, open actions and what isn't known yet. Each meeting's Doc holds the summary, decisions, actions with owners, open questions, risks, projects, who was invited and new terms. Full transcripts are included so Claude can quote what was said; turn them off to keep the Docs short. The PI plan, finished jobs, stories and maps each go in a Doc of their own. Your ratings, practice and how you use Jonas never go to Drive.")
                }
                Section {
                    Button(savingPast ? "Saving…" : "Save everything now") {
                        savingPast = true
                        Task {
                            savedCount = await drive.saveAll(store.keptMeetings, glossary: store.glossary, discussions: store.discussions)
                            drive.saveDiscussionsIfOn(store)
                            await drive.saveCurrent(store)
                            savingPast = false
                        }
                    }
                    .disabled(savingPast)
                    if let n = savedCount { Text(n == 1 ? "1 meeting saved." : "\(n) meetings saved.").foregroundStyle(Theme.inkSecondary) }
                    if on, !store.keptMeetings.isEmpty, !drive.canSaveCurrent(store) {
                        Text(store.rebuildingProjects ? "Project documents wait until your projects are rebuilt." : "Project documents are waiting for iCloud.")
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    if let d = drive.lastSaved {
                        Text("Last saved \(d.formatted(date: .omitted, time: .shortened))").foregroundStyle(Theme.inkSecondary)
                    }
                    Button("Disconnect Google Drive", role: .destructive) { drive.disconnect(); on = false }
                } footer: {
                    Text("Disconnecting stops saving. Docs already in your Drive stay there.")
                }
            }
            if let p = drive.problem {
                Section { Text(p).foregroundStyle(Theme.warning) }
            }
        }
    }

    private func connect() async {
        guard let url = drive.signInURL() else { return }
        do {
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: GoogleDrive.callbackScheme,
                                                          preferredBrowserSession: .shared)
            await drive.finishSignIn(callback: callback)
            on = GoogleDrive.isOn
            await drive.saveCurrent(store)
        } catch {
            // The user closed the sign-in sheet: nothing to report.
        }
    }
}

struct ModelSettings: View {
    @State private var model = AppSettings.model
    @State private var opus = AppSettings.opusForSummaries
    var body: some View {
        DetailPage(title: "Claude model") {
            Section("Live briefs") {
                ForEach(BriefModel.allCases) { m in
                    Button { model = m; AppSettings.model = m } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name).foregroundStyle(Theme.ink)
                                Text(m.blurb).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            if model == m { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityAddTraits(model == m ? .isSelected : [])
                }
            }
            Section {
                Toggle("Use Opus for summaries and Ask", isOn: $opus)
                    .onChange(of: opus) { _, v in AppSettings.opusForSummaries = v }
            } footer: {
                Text("After a meeting there's no rush, so the deeper model writes the summary and answers your questions. It costs a little more on your key.")
            }
        }
    }
}

struct NameSettings: View {
    @State private var userName = AppSettings.userName
    var body: some View {
        DetailPage(title: "Your name") {
            Section {
                TextField("Your name", text: $userName)
                    .nameContent()
                    .onChange(of: userName) { _, v in AppSettings.userName = v }
            } footer: {
                Text("So a brief can tell you when something is asked of you. Sent to the AI with each brief.")
            }
        }
    }
}

struct KeySettings: View {
    @State private var keyField = ""
    @State private var hasKey = Keychain.readAPIKey() != nil
    @State private var removing = false
    var body: some View {
        DetailPage(title: "Claude key") {
            Section {
                if hasKey {
                    Label("Key saved", systemImage: "checkmark.seal")
                    Button("Remove key", role: .destructive) { removing = true }
                        .confirmationDialog("Remove the key from all your devices?", isPresented: $removing, titleVisibility: .visible) {
                            Button("Remove key", role: .destructive) { Keychain.deleteAPIKey(); hasKey = false }
                        } message: { Text("It syncs through iCloud Keychain, so removing it here removes it everywhere. You can paste it again any time.") }
                } else {
                    SecureField("sk-ant-…", text: $keyField)
                        .noAutoCaps()
                        .autocorrectionDisabled()
                    Button("Save key") {
                        if Keychain.saveAPIKey(keyField) {
                            keyField = ""
                            hasKey = true
                        }
                    }
                    .disabled(keyField.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Your own AI key, kept in your Keychain. With iCloud Keychain on, your other devices get it too, encrypted by Apple so only you can read it. Create one at console.anthropic.com.")
            }
            Section {
                Stepper(value: Binding(get: { AppSettings.pastMeetingCount },
                                       set: { AppSettings.pastMeetingCount = $0 }), in: 0...10) {
                    Text(AppSettings.pastMeetingCount == 0 ? "Past meetings used: none" : "Past meetings used: \(AppSettings.pastMeetingCount)")
                }
            } footer: {
                Text("How many earlier meetings' summaries each brief gets as background.")
            }
        }
    }
}

/// What a calendar invite adds to briefs (0.9.5). Names go as first name and last initial.
struct InviteSettings: View {
    @State private var names = AppSettings.sendInvitees
    @State private var agenda = AppSettings.sendAgenda

    static var line: String {
        switch (AppSettings.sendInvitees, AppSettings.sendAgenda) {
        case (true, true): return "People and agenda"
        case (true, false): return "People"
        case (false, true): return "Agenda"
        case (false, false): return "Off"
        }
    }

    var body: some View {
        DetailPage(title: "From the calendar invite") {
            Section {
                Toggle("Who's invited", isOn: $names)
                    .onChange(of: names) { _, v in AppSettings.sendInvitees = v }
            } footer: {
                Text("First name and last initial, like Sam K., with the role from your people list, so briefs and actions name the right person. Your own name is left out.")
            }
            Section {
                Toggle("The invite's agenda", isOn: $agenda)
                    .onChange(of: agenda) { _, v in AppSettings.sendAgenda = v }
            } footer: {
                Text("The description in the invite. Links, phone numbers and meeting IDs are removed on this \(Platform.deviceWord) first.")
            }
        }
    }
}

struct SyncSettings: View {
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var sync = CloudSync.shared
    @State private var syncOn = CloudSync.isOn
    var body: some View {
        DetailPage(title: "Sync with iCloud") {
            Section {
                Toggle("Sync with iCloud", isOn: $syncOn)
                    .onChange(of: syncOn) { _, on in Task { await CloudSync.shared.setOn(on, store: store) } }
            } footer: {
                Text(sync.statusText + " Your Claude key syncs separately, through iCloud Keychain.")
            }
        }
    }
}

struct RemindersSettings: View {
    @State private var remindersOn = CalendarReminders.isOn
    @State private var leadMinutes = CalendarReminders.leadMinutes
    @State private var briefsOn = CalendarReminders.briefsOn
    @State private var remindersBlocked = false
    var body: some View {
        DetailPage(title: "Reminders") {
            Section {
                Toggle("Remind me to record", isOn: $remindersOn)
                    .onChange(of: remindersOn) { _, on in
                        Task {
                            if on, !(await CalendarReminders.shared.requestAccess()) {
                                remindersOn = false
                                remindersBlocked = true
                                return
                            }
                            remindersBlocked = false
                            CalendarReminders.isOn = on
                            await CalendarReminders.shared.reschedule()
                        }
                    }
                if remindersOn {
                    Stepper(value: $leadMinutes, in: 1...10) {
                        Text(leadMinutes == 1 ? "1 minute before" : "\(leadMinutes) minutes before")
                    }
                    .onChange(of: leadMinutes) { _, v in
                        CalendarReminders.leadMinutes = v
                        Task { await CalendarReminders.shared.reschedule() }
                    }
                    Toggle("Meeting brief, 30 minutes before", isOn: $briefsOn)
                        .onChange(of: briefsOn) { _, on in
                            CalendarReminders.briefsOn = on
                            Task { await CalendarReminders.shared.reschedule() }
                        }
                    NavigationLink("Calendars") { CalendarPickerView() }
                }
            } footer: {
                Text(remindersBlocked
                     ? "Jonas needs Full Access to calendars and permission to notify. Turn them on in the Settings app, under Jonas."
                     : "A notification before each meeting on this \(Platform.deviceWord)'s calendars. Tap it to start recording. Meetings started by hand take the name of the calendar event happening now. Who's invited and the agenda go with briefs only if you leave them on in Settings, From the calendar invite.")
            }
        }
    }
}

#if os(macOS)
struct ListenSettings: View {
    @State private var macSource = MacListenSource.current
    var body: some View {
        DetailPage(title: "Listen to") {
            Section {
                Picker("Listen to", selection: $macSource) {
                    ForEach(MacListenSource.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: macSource) { _, v in MacListenSource.current = v }
            } footer: {
                Text("The call and your microphone hears a Teams or Zoom call directly, and your own words, which are marked as yours. Headphones work best. Takes effect at the next meeting.")
            }
        }
    }
}
#else
struct ReadAloudSettings: View {
    @State private var speak = AppSettings.speakBriefs
    var body: some View {
        DetailPage(title: "Read briefs aloud") {
            Section {
                Toggle("Read briefs aloud", isOn: $speak)
                    .onChange(of: speak) { _, v in AppSettings.speakBriefs = v }
            } footer: {
                Text(ReadAloudNote.settings)
            }
        }
    }
}
#endif

struct LookSettings: View {
    @AppStorage("appearance") private var appearance = "dark"
    var body: some View {
        DetailPage(title: "Appearance") {
            Section {
                Picker("Appearance", selection: $appearance) {
                    Text("Dark").tag("dark")
                    Text("Light").tag("light")
                    Text("Match \(Platform.deviceWord)").tag("system")
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

/// Follow-ups Jonas writes by itself, and whom it leaves alone (0.20).
struct FollowUpSettings: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var on = FollowUps.isOn
    @State private var most = FollowUps.most
    @State private var days = FollowUps.days

    var body: some View {
        let never = store.learned.never
        DetailPage(title: "Follow-ups") {
            Section {
                Toggle("Write follow-ups for me", isOn: $on).onChange(of: on) { _, v in FollowUps.isOn = v }
                if on { Stepper("At most \(most) a day", value: $most, in: 1...10).onChange(of: most) { _, v in FollowUps.most = v } }
                Stepper("Quiet after \(days) days", value: $days, in: 2...21).onChange(of: days) { _, v in FollowUps.days = v }
            } footer: {
                Text("When this is on, opening Today sends the AI each action that went quiet: the action, who has it, its meeting's record and what was said about it. Each follow-up is one AI call. Nothing goes to anyone until you send it from Mail. Gone quiet, in Work, is worked out on this \(Platform.deviceWord) and needs no AI.")
            }
            Section("Never follow up with") {
                ForEach(never, id: \.self) { n in
                    HStack {
                        Text(n)
                        Spacer()
                        Button("Remove") { store.neverFollowUp(n, false) }.foregroundStyle(Theme.accentText).buttonStyle(.borderless).accessibilityLabel("Remove \(n)")
                    }
                }
                Menu("Add someone") {
                    ForEach(store.everyone.filter { p in !never.contains { KnowHow.plain($0) == KnowHow.plain(p) } }, id: \.self) { p in Button(p) { store.neverFollowUp(p, true) } }
                }
                .foregroundStyle(Theme.accentText)
            }
        }
    }
}

/// Sound and feel, each on its own, and every drum to try (0.19).
struct DrumSettings: View {
    @State private var sound = TubeDrums.soundOn
    @State private var feel = TubeDrums.feelOn

    static var line: String {
        let s = TubeDrums.soundOn, f = TubeDrums.feelOn && TubeDrums.canFeel
        return s && f ? "Sound and feel" : s ? "Sound" : f ? "Feel" : "Off"
    }

    var body: some View {
        DetailPage(title: "Drums") {
            Section {
                Toggle("Sound", isOn: $sound).onChange(of: sound) { _, v in TubeDrums.soundOn = v }
                if TubeDrums.canFeel { Toggle("Feel", isOn: $feel).onChange(of: feel) { _, v in TubeDrums.feelOn = v } }
            } footer: {
                Text("Silent mode turns the sound off. While a meeting records there is never a sound, so drums don't get into your transcript. With sound on, recording starts just after the drums, under a second later.")
            }
            Section("Try them") {
                ForEach(Drum.allCases.filter { $0.file != nil || TubeDrums.canFeel }) { d in
                    Button { TubeDrums.strike(d) } label: {
                        LabeledContent(d.title) { Text(d.file == nil ? "Felt only" : "").foregroundStyle(Theme.inkSecondary) }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).frame(minHeight: 32)
                    .accessibilityHint("Plays it")
                }
            }
        }
    }
}

struct PrivacyNote: View {
    var body: some View {
        DetailPage(title: "What leaves this \(Platform.deviceWord)") {
            Section {
                Text("Speech is turned into text by Apple's speech recognizer, on this \(Platform.deviceWord) when it supports it.")
                Text("When you talk to Jonas, your words are turned into text the same way and sent like a typed question; the sound isn't kept. Answers are spoken by Apple's voices on this \(Platform.deviceWord).")
                Text("Voices are told apart on this \(Platform.deviceWord). The transcript then goes to the AI with a first name and last initial before each line, or \u{201C}Voice 2\u{201D} for someone without a name. What a voice sounds like never leaves your own devices.")
                Text("When you tap Brief me, ask your meetings, or end a meeting, the meeting's text and your notes, glossary, people list (first name, last initial and role), your name and short summaries of past meetings go to the AI (Claude, made by Anthropic) to write the brief or answer. Nothing is sent without a saved key.")
                Text("After a meeting's summary is written, each project's status page goes to the AI with that meeting's summary, decisions, questions, risks and actions, and with transcripts of up to 3 recent meetings on the same project or series, so Claude can suggest status changes.")
                Text("In a discussion with your meetings, each follow-up question goes to the AI with the earlier questions and answers of that discussion and the meetings' records. Discussions are kept on this \(Platform.deviceWord) and in your own iCloud.")
                Text("Asking about an action sends the action, its meeting's record and matching transcript, your glossary, people list and name to the AI, like a discussion. Drafts open in Mail or Teams for you to finish; the app never sends either. A Teams chat opens with the person's work address and your words, through Microsoft's own link. Your work email stays on this \(Platform.deviceWord).")
                Text("A Jira export you import stays on this \(Platform.deviceWord) and in your own iCloud; the app never reaches Jira. Jira items go to the AI only when you draft acceptance criteria, check a meeting against Jira, use Talk it through, have briefs in a meeting about that project (its open epics and sprint items, unless you leave Jira out), or ask a question Claude looks them up for, and then only the items involved.")
                Text("Ranking, the Inbox, Prep and reports are worked out on this \(Platform.deviceWord); nothing is sent for them.")
                Text("Photos and files (PDFs, pictures, plain text) you add during a meeting go to the AI with the next brief, and with a question about the meeting, so Claude can read them. They're kept beside your meetings: with sync on, in your own private iCloud and on your other devices, and with Google Drive connected, in your Jonas Drive folder.")
                Text("Asking your meetings lets Claude look things up in the app (meetings and their transcripts, project pages, actions, Jira, earlier discussions and action chats with their drafts, the glossary and people); only what it looks up goes to the AI, and it can't change anything: it can only suggest a change, which happens when you tap to confirm.")
                Text("Your position on a project goes to the AI with every brief, summary, status update and question about that project, so it reads your view first. Risk columns, owners and scores go with the project's status.")
                Text("After a summary, the status update also gets how many of that project's Jira items are late and not started (a count, no keys), your answers to its open questions, and your reason for a status you set.")
                Text("From the calendar invite of a meeting you record, the first name and last initial of who's invited, their role from your people list, and the invite's description go to the AI with briefs, questions during the meeting and the summary. Links, phone numbers and meeting IDs are removed first. Turn either off in Settings, From the calendar invite. A name you tap as who's talking goes the same way.")
                Text("When a meeting has a project, briefs also send that project's status page, open actions, what's still open and matching Jira items. You can leave any of them out from the line under the meeting's title.")
                Text("With Google Drive connected, your meetings (with everyone invited) and discussions are saved to your own Drive. Project pages with your position, risks, decisions and open actions, a list of what's open now, your people list and your glossary are kept current there. Transcripts are included unless you turn them off. Jonas can see only the files it made there.")
                Text("Your standing notes go to the AI when they apply: with briefs, summaries, questions and chats about that action, project, team or subject, or always for one marked Everything. With Google Drive connected, they're kept there too, with your teams and who's in them, in one document called \u{201C}Jonas · how we work\u{201D}.")
                Text("When you mark a brief, summary, answer or draft as great, that piece and your reasons go to the AI as an example the next time it writes one. What you say was wrong goes with that meeting's next briefs and summary, and with questions about it. Ratings and the count of suggestions you keep stay on your devices and in your own iCloud, never in Google Drive. How dates, owners and decisions changed goes with a project's status update and with questions about it, and is on its page in Google Drive.")
                Text("If you turn on Write follow-ups for me, opening Today sends the AI the actions other people have that went quiet, one call each: the action, who has it, its meeting's record and what was said about it. The drafts, and whom you never follow up with, stay on your devices and in your own iCloud. You send each one from Mail, or don't.")
                Text("When you make slides, write how a project got here, or practice for its hard questions, that project's page goes to the AI: its lines with their history, your position and answers, and its open actions, with names as a first name and last initial. Practice answers go as text; the sound isn't kept. What's made stays on your devices and in your own iCloud. With Google Drive connected, stories are kept there too, unless you turn that off; practice never is. One page to paste is made on this \(Platform.deviceWord).")
                Text("Triage is worked out on this \(Platform.deviceWord). When you add a PI plan, what you add and your project names go to the AI once to be read; pictures and files aren't kept. The plan's objectives go along when you make slides, a story, practice or a job for that project. The plan and your triage answers stay on your devices and in your own iCloud. With Google Drive connected, the plan is kept there too, unless you turn that off; triage answers never are.")
                Text("When you clean up your risks, or say one isn't a risk, your open risks, what was said about them and the projects' next dates go to the AI once, with owners as a first name and last initial. After a meeting, what you said weren't risks goes with the project's status update, so they aren't added again.")
                Text("When you open Your morning, out loud, your projects' status, what's new on them, your top three actions and what went quiet go to the AI once a day to be written as a talk, with names as a first name and last initial. Today's meetings are added on this \(Platform.deviceWord), and Apple's voices say it here. It's kept on this \(Platform.deviceWord) for the day.")
                Text("When you give Jonas a job, what it needs goes to the AI: the project's page and history, or the records of the meetings you chose, and for an agenda what the people coming owe. For your own job, what it looks up. Jobs stay on your devices and in your own iCloud and, with Google Drive connected, are kept there too, unless you turn that off. What was done without asking and how often you use each feature never go to Drive.")
                Text("When you set up your organization, what you paste or photograph and your people list go to the AI once, with full names. After that your teams go with each summary and project update, and when a question needs them, as first names and last initials. Answers you save to open questions go with that project's briefs, summaries and updates, and when you ask Jonas something. When you talk through a map, your answers, the map, your teams and people list, and either who meets with whom or lines from your meetings and notes about it go to the AI. Maps stay on your devices and in your own iCloud and, with Google Drive connected, are kept there too, unless you turn that off.")
                Text("Email addresses come from the last year of invites on your calendar, or from you. They're kept with your meetings, in your own iCloud with sync on. They never go to the AI or to Google Drive; they're used only in the emails and invites you open.")
                Text("When Today opens a meeting's brief, the AI is asked once for its first line. It gets the meeting's title, the first name and last initial of who's coming (unless you turned that off in From the calendar invite), and what the brief shows: open questions, what's owed, milestones, Jira items and recent changes. The rest of the brief, and Today, are worked out on this \(Platform.deviceWord).")
                Text("Otherwise your calendar is read only on this \(Platform.deviceWord), for reminders, meeting names and Prep.")
                Text("With sync on, meetings, your glossary, people list, notes, email addresses and project status pages are also kept in your own private iCloud, which only you can see.")
                Text("Your Claude key is kept in your Keychain and syncs to your other devices through iCloud Keychain, encrypted by Apple. It goes only to the AI's own service, to sign your requests.")
                Text("No account, no analytics.")
            }
            .font(Theme.callout)
        }
    }
}

// MARK: Team glossary

/// The team glossary on its own screen: search, a To check filter for terms Claude added, one decision per term.
struct GlossaryView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var showPaste = false

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", toCheck = "To check", byClaude = "Added by Claude"
        var id: String { rawValue }
    }

    private var shown: [GlossaryTerm] {
        GlossaryList.filter(store.glossary, query: query, toCheckOnly: filter == .toCheck, byClaudeOnly: filter == .byClaude,
                            toCheck: Set(store.termsWorthALook.map(\.id)))
    }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { f in
                        Text(f == .toCheck ? "To check · \(store.termsWorthALook.count)" : f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            Section {
                if shown.isEmpty {
                    Text(store.glossary.isEmpty ? "No terms yet. Claude adds them as it meets them, or paste a list." : "No terms match.")
                        .foregroundStyle(Theme.inkSecondary)
                }
                ForEach(shown) { t in
                    NavigationLink { TermEditView(original: t).environmentObject(store) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(t.term).font(Theme.body.weight(.semibold))
                                if store.termsWorthALook.contains(where: { $0.id == t.id }) {
                                    Text("To check")
                                        .font(Theme.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.ground)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Capsule().fill(Theme.live))
                                }
                            }
                            Text(t.meaning).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                        }
                    }
                }
                .onDelete { offsets in
                    let gone = Set(offsets.map { shown[$0].id })
                    store.changeGlossary(gone.count == 1 ? "Deleted a term" : "Deleted \(gone.count) terms", store.glossary.filter { !gone.contains($0.id) })
                }
            }
            Section {
                Button { showPaste = true } label: { Label("Paste a list", systemImage: "doc.on.clipboard") }
            }
        }
        .searchable(text: $query, prompt: "Search \(store.glossary.count) terms")
        .scrollContentBackground(.hidden)
        .screenBackground()
        .font(Theme.body)
        .navigationTitle("Team glossary")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { TermEditView(original: nil).environmentObject(store) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a term")
            }
        }
        .sheet(isPresented: $showPaste) { GlossaryPasteView().environmentObject(store).sheetStyle() }
    }
}

/// One term: fix the meaning, then one decision, Looks right. Also adds a new term.
struct TermEditView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    let original: GlossaryTerm?
    @State private var term = ""
    @State private var meaning = ""

    var body: some View {
        Form {
            if let o = original, let from = o.addedFrom {
                Section {
                    Text(o.needsCheck ? "Claude added this from \(from). Is the meaning right for your team?" : "Claude added this from \(from).")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
            Section("Term") {
                TextField("Term, like API", text: $term).autocorrectionDisabled()
            }
            Section("Plain meaning") {
                TextField("Plain meaning", text: $meaning, axis: .vertical).lineLimit(2...6)
            }
            Section {
                Button(original == nil ? "Add term" : "Looks right") {
                    store.saveTerm(GlossaryTerm(term: term, meaning: meaning, addedFrom: original?.addedFrom, checked: true),
                                   replacing: original)
                    dismiss()
                }
                .font(Theme.body.weight(.semibold))
                .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || meaning.trimmingCharacters(in: .whitespaces).isEmpty)
                if let o = original {
                    Button("Delete term", role: .destructive) {
                        store.changeGlossary("Deleted \(o.term)", store.glossary.filter { $0.id != o.id })
                        dismiss()
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .font(Theme.body)
        .navigationTitle(original == nil ? "New term" : original!.term)
        .inlineTitle()
        .onAppear {
            term = original?.term ?? ""
            meaning = original?.meaning ?? ""
        }
    }
}

/// The prompt people copy into their own AI assistant to draft a glossary in the paste format.
enum GlossaryPrompt {
    static let text = """
    Make a glossary of the terms, acronyms, team names, systems and tools that come up in my work meetings. \
    Use everything you know about my work and our past conversations.

    Write one term per line in exactly this form:
    Term: plain meaning in under 15 words

    Rules:
    - No bullets, numbers, headings, bold text or blank lines. Only the lines themselves.
    - Explain each term in plain words someone who isn't an engineer would understand.
    - Spell out every acronym in its meaning, for example "API: Application Programming Interface, a way for two programs to talk".
    - Leave out people's names, personal information, and anything confidential or sensitive.
    - If you aren't sure what a term means, give your best guess and end the line with (check).
    - List the terms I'm most likely to hear in meetings first.
    """
}

/// Paste many glossary terms at once, one "Term: meaning" per line.
struct GlossaryPasteView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var promptCopied = false

    private var found: [GlossaryTerm] { Glossary.parse(text) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Let your AI write it")
                            .font(Theme.heading())
                        Text("1. Copy the prompt.\n2. Paste it into Claude, ChatGPT or another assistant that knows your work.\n3. Copy its answer, come back, and tap Paste from clipboard.")
                            .font(Theme.callout)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            Platform.pasteboardString = GlossaryPrompt.text
                            promptCopied = true
                        } label: {
                            Label(promptCopied ? "Prompt copied" : "Copy the prompt",
                                  systemImage: promptCopied ? "checkmark" : "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityHint("Copies instructions for an AI assistant to write your glossary in the right format.")
                        DisclosureGroup("See the prompt") {
                            Text(GlossaryPrompt.text)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.inkSecondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }
                        .font(Theme.subheadline)
                        .frame(minHeight: 44)
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Or write your own")
                            .font(Theme.heading())
                        Text("One term per line, like API: Application Programming Interface. A pasted meaning replaces the old one for the same term. Lines ending in (check) are guesses worth confirming.")
                            .font(Theme.callout)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        if let s = Platform.pasteboardString { text = s }
                    } label: {
                        Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    TextEditor(text: $text)
                        .font(Theme.callout)
                        .autocorrectionDisabled()
                        .noAutoCaps()
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 220)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                        .accessibilityLabel("Glossary list")

                    Text(found.count == 1 ? "1 term found" : "\(found.count) terms found")
                        .font(Theme.subheadline)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding()
            }
            .navigationTitle("Paste a list")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(found.count)") {
                        store.importTerms(found)
                        dismiss()
                    }
                    .disabled(found.isEmpty)
                }
            }
        }
    }
}

/// Chooses which calendars get meeting reminders. None chosen means all.
struct CalendarPickerView: View {
    @State private var chosen = CalendarReminders.calendarIDs
    private let calendars = CalendarReminders.shared.calendars.map { (id: $0.calendarIdentifier, title: $0.title, source: $0.source.title) }

    var body: some View {
        List {
            Section {
                ForEach(calendars, id: \.id) { cal in
                    Button {
                        if chosen.contains(cal.id) { chosen.remove(cal.id) } else { chosen.insert(cal.id) }
                        CalendarReminders.calendarIDs = chosen
                        Task { await CalendarReminders.shared.reschedule() }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cal.title).foregroundStyle(Theme.ink)
                                Text(cal.source).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            Spacer()
                            if chosen.contains(cal.id) {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accentText)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityAddTraits(chosen.contains(cal.id) ? .isSelected : [])
                }
            } footer: {
                Text(chosen.isEmpty ? "None chosen, so every calendar is watched." : "Only the checked calendars are watched.")
            }
        }
        .navigationTitle("Calendars")
    }
}


/// Start the projects over: every summary written again with the current rules, then each status page built from
/// its meetings, oldest first. The pages as they were are kept in a copy first, so this can be undone (0.8.2).
struct ProjectsSettings: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var confirm = false
    @State private var progress: String?
    @State private var backup: URL?

    private var meetings: [Meeting] {
        store.keptMeetings.filter { $0.summary != nil && $0.endedAt != nil && !$0.laps.isEmpty }
            .sorted { $0.startedAt < $1.startedAt }
    }

    var body: some View {
        DetailPage(title: "Projects") {
            Section {
                Text("Projects come from each meeting's summary, and each project's status page is built from its meetings. Your meetings, transcripts and briefs are never changed by anything here.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                Button(role: .destructive) { confirm = true } label: {
                    HStack(spacing: 8) {
                        if progress != nil { ProgressView() }
                        Text(progress ?? "Rebuild projects from scratch")
                    }
                }
                .disabled(progress != nil || meetings.isEmpty)
                if let undo = store.pagesUndo, progress == nil {
                    Button("Undo: \(undo.label)") { store.undoPages() }
                }
                if let backup, progress == nil, store.pagesUndo == nil {
                    Button("Undo: put the old status pages back") {
                        store.restoreProjects(from: backup)
                        self.backup = nil
                        Platform.announce("Old status pages put back")
                    }
                }
            } footer: {
                Text("Writes the summary of each of your \(meetings.count) meetings again, then builds every status page from them, oldest first. About two Claude calls per meeting, from your key. The pages as they are now are kept, so you can put them back.")
            }
        }
        .confirmationDialog("Rebuild projects from scratch?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Rebuild", role: .destructive) { Task { await rebuild() } }
        } message: {
            Text("Status pages are cleared and built again. Lines you confirmed will need confirming again. Meetings are not changed.")
        }
    }

    private func rebuild() async {
        store.rebuildingProjects = true   // the documents in Drive wait until the pages are back
        // The user's own names stay: each project starts again empty (0.13).
        let named = store.projects.map { ProjectStatus(name: $0.name, aliases: $0.aliases, updatedAt: Date()) }
        backup = store.resetProjects()
        for p in named { store.saveProject(p) }
        let list = meetings
        for (i, m) in list.enumerated() {
            progress = "Rewriting summaries: \(i + 1) of \(list.count)"
            _ = await Summarizer.summarize(meetingID: m.id, store: store, foldStatus: false)
        }
        for (i, m) in list.enumerated() {
            progress = "Building status pages: \(i + 1) of \(list.count)"
            await StatusUpdater.update(meetingID: m.id, store: store)
        }
        progress = nil
        store.rebuildingProjects = false
        await GoogleDrive.shared.saveCurrent(store)
    }
}

/// Settings, Recent changes: the last 30 changes, each with Undo.
struct RecentChangesView: View {
    @ObservedObject var center = UndoCenter.shared

    var body: some View {
        DetailPage(title: "Recent changes") {
            Section {
                if center.recent.isEmpty {
                    Text("Changes you make show here, each with Undo. The list clears when the app restarts.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                ForEach(center.recent) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.label).font(Theme.callout).foregroundStyle(Theme.ink)
                            Text(e.at.formatted(date: .omitted, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Button("Undo") { center.undo(e.id) }.foregroundStyle(Theme.accentText)
                    }
                }
            } footer: {
                Text("Shake your iPhone to undo the latest change.")
            }
        }
    }
}



/// What counts as an action, what the app has learned, and due-day reminders (0.8.3).
struct ActionSettings: View {
    @State private var rule = AppSettings.actionRule
    @State private var examples = ActionLearning.examples
    @State private var reminders = DueReminders.isOn

    var body: some View {
        DetailPage(title: "Action items") {
            Section {
                TextField("For example: only when a person says they'll do it", text: $rule, axis: .vertical)
                    .onChange(of: rule) { _, v in AppSettings.actionRule = v }
            } header: { Text("What counts as an action") } footer: {
                Text("Goes to Claude with each summary. It only decides Actions or Maybe; Claude still lists everything.")
            }
            Section {
                if examples.isEmpty {
                    Text("Nothing yet. When you mark an item \"Just discussion\", items like it show under Maybe.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                ForEach(examples, id: \.self) { e in Text(e).font(Theme.callout) }
                    .onDelete { offsets in
                        var list = examples
                        list.remove(atOffsets: offsets)
                        ActionLearning.examples = list
                        examples = list
                    }
                if !examples.isEmpty {
                    Button("Clear all", role: .destructive) { ActionLearning.examples = []; examples = [] }
                }
            } header: { Text("What the app has learned") } footer: {
                Text("Items like these show under Maybe instead of Actions. Nothing is hidden or sent to Claude. Swipe to remove one.")
            }
            Section {
                Toggle("Remind me on the day", isOn: $reminders)
                    .onChange(of: reminders) { _, v in DueReminders.isOn = v }
            } footer: {
                Text("A quiet notification at 8 am on the day one of your actions is due.")
            }
        }
    }
}
