import SwiftUI
#if os(iOS)
import UIKit
#endif

// Settings, from the approved picture of 2026-12-27 (0.31): what's wrong first, five groups with their switches right there, and a search. A sheet on
// iPhone; on iPad and Mac a page with the groups on the left. The pages behind each line are in SettingsView.swift.

/// One thing to set: a switch, a page, or a switch with a page behind its words.
private struct Setting: Identifiable {
    let title: String
    var detail = ""
    var value: String?
    var on: Binding<Bool>?
    /// Made when it's opened, never for a list (0.62.1): every page behind every line was built before Settings showed.
    var page: (() -> AnyView)?
    /// Other words someone may look for.
    var also = ""
    var id: String { title }

    init(title: String, detail: String = "", value: String? = nil, on: Binding<Bool>? = nil, also: String = "") {
        self.title = title; self.detail = detail; self.value = value; self.on = on; self.also = also
    }
    init(title: String, detail: String = "", value: String? = nil, on: Binding<Bool>? = nil, page: @autoclosure @escaping () -> AnyView, also: String = "") {
        self.title = title; self.detail = detail; self.value = value; self.on = on; self.page = page; self.also = also
    }
}

/// A page made when it's shown.
private struct Later: View { let make: () -> AnyView; var body: some View { make() } }

private struct SettingSection: Identifiable { let title: String; let rows: [Setting]; var id: String { title } }

enum SettingsGroup: String, CaseIterable, Identifiable {
    case meetings = "Meetings", writes = "What Jonas writes", voice = "Voice and haptics", knows = "What Jonas knows", alone = "Without asking"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .meetings: return "waveform"; case .writes: return "pencil"; case .voice: return "speaker.wave.2"; case .knows: return "book"; case .alone: return "sparkles" }
    }
}

struct SettingsView: View {
    /// iPad and Mac: a page of its own, not a sheet.
    var wide = false
    var start: SettingsGroup = .meetings
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sync = CloudSync.shared
    @ObservedObject private var drive = GoogleDrive.shared
    @ObservedObject private var undo = UndoCenter.shared
    @ObservedObject private var usage = UsageLog.shared
    @AppStorage("appearance") private var appearance = "dark"
    @State private var words = ""
    @State private var picked: SettingsGroup?
    // Most settings live in UserDefaults: lines are read again after a tap and on coming back.
    @State private var tick = 0
    /// Who speaks: Alfred, Oliver, or Apple's best where neither is here.
    private var voice: String { AlfredMaker.isWanted || Demo.isOn && !AppSettings.oliver ? "Alfred" : AppSettings.oliver ? "Oliver" : "Apple\u{2019}s" }
    @State private var look = 0
    @ObservedObject private var reports = CrashNotes.shared

    var body: some View {
        page.task(id: tick) { await find() }
    }

    private func find() async {
        let terms = store.glossary, kept = store.keptMeetings
        let n = await Task.detached(priority: .utility) { GlossaryFocus.worthALook(terms, meetings: kept).count }.value
        if !Task.isCancelled { look = n }
    }

    @ViewBuilder private var page: some View {
        if wide {
            ScrollView {
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 14) { title; search; if words.isEmpty { hub } else { found } }.frame(maxWidth: 460)
                    if words.isEmpty {
                        let g = picked ?? start
                        VStack(alignment: .leading, spacing: 14) { groupTitle(g); sections(g) }.frame(maxWidth: 560)
                    }
                }
                .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground().deskPageTitle("Settings").tint(Theme.switchOn)
            .onAppear { tick += 1 }
        } else {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { title; Spacer(); doneButton }
                        search
                        if words.isEmpty { hub; version } else { found }
                    }
                    .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.immediately)
                .screenBackground().tint(Theme.switchOn)
                .navigationTitle("Settings").inlineTitle()
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .onAppear { tick += 1 }
            }
        }
    }

    private var title: some View { Text("Settings").font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
    private var doneButton: some View { Button("Done") { dismiss() }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44, alignment: .trailing) }
    private var version: some View {
        Text("Jonas \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity).padding(.top, 4)
    }

    private var search: some View {
        HStack(spacing: 10) {
            Pic(.find, 19, color: Theme.inkSecondary)
            TextField("Search settings", text: $words, prompt: Text("Search settings").foregroundStyle(Theme.inkSecondary)).textFieldStyle(.plain).font(Theme.Pic.plain).foregroundStyle(Theme.ink).noAutoCaps().autocorrectionDisabled()
            if !words.isEmpty {
                Button { words = "" } label: { Image(systemName: "xmark.circle.fill").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear").padding(.vertical, -12).padding(.trailing, -12)
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    // MARK: What's working

    private struct Trouble: Identifiable { let title: String; let detail: String; let page: AnyView; var id: String { title } }

    private var troubles: [Trouble] {
        var out: [Trouble] = []
        // Each device is told on its own; without it the user is one more name on the team (0.73).
        if AppSettings.userName.isEmpty { out.append(.init(title: "Jonas doesn\u{2019}t know who you are here", detail: "Add your name on this \(Platform.deviceWord)", page: AnyView(NameSettings()))) }
        if Keychain.readAPIKey() == nil { out.append(.init(title: "No AI key yet", detail: "Briefs and answers need one", page: AnyView(KeySettings()))) }
        if GoogleDrive.isOn, let p = drive.problem { out.append(.init(title: drive.connected ? "Google Drive didn\u{2019}t save" : "Google Drive stopped saving", detail: drive.connected ? p : "Sign in again to go on", page: AnyView(DriveSettings().environmentObject(store)))) }
        if CloudSync.isOn, sync.status == .unavailable { out.append(.init(title: "iCloud isn\u{2019}t available", detail: "Meetings stay on this \(Platform.deviceWord) until it is", page: AnyView(SyncSettings().environmentObject(store)))) }
        if !CalendarReminders.shared.hasCalendarAccess { out.append(.init(title: "Jonas can\u{2019}t see your calendar", detail: "So it doesn\u{2019}t know your meetings", page: AnyView(RemindersSettings()))) }
        return Demo.isOn ? [] : out
    }

    private var status: some View {
        let bad = troubles
        // Only what's really on is called working (0.73).
        let off = [CloudSync.isOn ? nil : "iCloud", GoogleDrive.isOn && drive.connected ? nil : "Google Drive"].compactMap { $0 }.filter { _ in !Demo.isOn }
        let names = ["AI key", "iCloud", "Google Drive", "calendar"].filter { n in !off.contains(n) && !bad.contains { $0.title.lowercased().contains(n.lowercased()) } }
        return card(spacing: 10) {
            ForEach(bad) { t in
                PageLink { t.page } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").font(Theme.iconLarge).foregroundStyle(Theme.warning).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) { Text(t.title).font(Theme.Pic.text).foregroundStyle(Theme.ink); Text(t.detail).font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        Text("Fix").font(Theme.Pic.subStrong).foregroundStyle(Theme.link)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.warning.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.warning, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            PageLink { ConnectionsPage().environmentObject(store) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle").font(Theme.iconLarge).foregroundStyle(Theme.live).frame(width: 40).accessibilityHidden(true)
                    names2(bad.isEmpty ? "Everything is working" : "The rest is working", names.joined(separator: ", ") + (off.isEmpty ? "" : ". Off: " + off.joined(separator: ", ")))
                    chevron
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: The groups

    @ViewBuilder private var hub: some View {
        status
        card(spacing: 2) {
            ForEach(SettingsGroup.allCases) { g in
                if wide {
                    Button { picked = g } label: { line(g.symbol, g.rawValue, detail(g), on: g == (picked ?? start)) }.buttonStyle(.plain).accessibilityAddTraits(g == (picked ?? start) ? .isSelected : [])
                } else {
                    PageLink { GroupPage(title: g.rawValue) { groupTitle(g); sections(g) } } label: { line(g.symbol, g.rawValue, detail(g)) }.buttonStyle(.plain)
                }
            }
        }
        card(spacing: 2) {
            PageLink { EmailSettings() } label: { line("envelope", "Email", AppSettings.workEmail.isEmpty ? "Where it\u{2019}s sent from and to" : "To \(AppSettings.workEmail)") }.buttonStyle(.plain)
            PageLink { RecentChangesView() } label: { line("arrow.uturn.backward", "Recent changes", undo.recent.isEmpty ? "None yet" : "\(undo.recent.count) to undo") }.buttonStyle(.plain)
            PageLink { UsagePage(wide: wide).environmentObject(store) } label: { line("chart.bar", "What Jonas uses", usage.book.isEmpty ? "Counted from now on" : "About \(UsageWords.money(usage.book.month(UsageBook.month(Date())).cost)) this month") }.buttonStyle(.plain)
            PageLink { CleanupView() } label: { line("wand.and.stars", "Clean up", "Export, sort, import") }.buttonStyle(.plain)
            PageLink { LookSettings() } label: { line("circle.lefthalf.filled", "Look", appearance == "system" ? "Same as this \(Platform.deviceWord)" : appearance.capitalized) }.buttonStyle(.plain)
            if !reports.notes.isEmpty { PageLink { ReportsPage() } label: { line("exclamationmark.bubble", "When Jonas closed by itself", reports.notes.count == 1 ? "1 report to send" : "\(reports.notes.count) reports to send") }.buttonStyle(.plain) }
            PageLink { PrivacyNote() } label: { line("lock", "What leaves this \(Platform.deviceWord == "Mac" ? "Mac" : "device")", "") }.buttonStyle(.plain)
        }
        if wide { version }
    }

    private func detail(_ g: SettingsGroup) -> String {
        switch g {
        case .meetings: return "Reminders, who is talking, invites"
        case .writes: return "Actions, follow-ups, AI model"
        case .voice: return [voice, AppSettings.speakBriefs ? "headphones only" : nil].compactMap { $0 }.joined(separator: ", ")
        case .knows: return "People, glossary, projects, your rules"
        case .alone:
            if store.work.paused { return "Paused" }
            let n = Did.Rule.allCases.filter { store.isOn($0) }.count
            return n == 0 ? "Off" : "\(n) on"
        }
    }

    private func groupTitle(_ g: SettingsGroup) -> some View {
        HStack(spacing: 12) { icon(g.symbol); Text(g.rawValue).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
    }

    @ViewBuilder private func sections(_ g: SettingsGroup) -> some View {
        ForEach(list(g)) { s in
            card(spacing: 0) {
                if !s.title.isEmpty { PicLabel(s.title) }
                ForEach(Array(s.rows.enumerated()), id: \.element.id) { n, r in row(r, first: n == 0) }
            }
        }
    }

    private func list(_ g: SettingsGroup) -> [SettingSection] {
        _ = tick
        func flag(_ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> { Binding(get: { _ = tick; return get() }, set: { set($0); tick += 1 }) }
        switch g {
        case .meetings:
            var before = [
                Setting(title: "Remind me before a meeting", detail: "Opens its brief. Never records by itself", value: !CalendarReminders.isOn ? "Off" : CalendarReminders.briefsOn ? "30 min" : "\(CalendarReminders.leadMinutes) min", page: AnyView(RemindersSettings()), also: "reminders notification calendar"),
                Setting(title: "Use the invite", detail: "People and agenda help the brief", on: flag({ AppSettings.sendInvitees || AppSettings.sendAgenda }, { AppSettings.sendInvitees = $0; AppSettings.sendAgenda = $0 }), page: AnyView(InviteSettings()), also: "calendar invitees agenda"),
            ]
            #if os(iOS)
            before.append(Setting(title: "Record with one press", detail: "The Action button or Control Center", page: AnyView(OnePressPage()), also: "action button control center shortcut"))
            #endif
            var during = [
                Setting(title: "Tell voices apart", detail: "Who said what, on your own devices", on: flag({ AppSettings.tellVoices }, { AppSettings.tellVoices = $0 }), page: AnyView(VoicesSettings()), also: "speakers who is talking know people"),
                Setting(title: "Tap me when I\u{2019}m needed", detail: cue, value: SpeakUpCue.onName || SpeakUpCue.nudgeMinutes > 0 || SpeakUpCue.autoBriefMinutes > 0 ? "On" : "Off", page: AnyView(CueSettingsForm()), also: "name nudge automatic briefs"),
            ]
            #if os(macOS)
            during.append(Setting(title: "Listen to", detail: "The call, your microphone, or both", value: MacListenSource.current.label, page: AnyView(ListenSettings()), also: "microphone audio"))
            #endif
            let cals = CalendarReminders.shared.hasCalendarAccess ? CalendarReminders.shared.calendars.filter { CalendarReminders.calendarIDs.isEmpty || CalendarReminders.calendarIDs.contains($0.calendarIdentifier) }.map(\.title) : []
            return [SettingSection(title: "BEFORE", rows: before), SettingSection(title: "DURING", rows: during),
                    SettingSection(title: "CALENDARS", rows: [Setting(title: "Look in", detail: cals.isEmpty ? "No calendar yet" : cals.prefix(3).joined(separator: ", "), value: cals.isEmpty ? nil : "\(cals.count)", page: AnyView(cals.isEmpty ? AnyView(RemindersSettings()) : AnyView(CalendarPickerView())), also: "calendars")])]
        case .writes:
            return [SettingSection(title: "", rows: [
                Setting(title: "Your name", detail: "So a brief knows when it\u{2019}s about you", value: AppSettings.userName.isEmpty ? "Not set" : AppSettings.userName, page: AnyView(NameSettings())),
                Setting(title: "What counts as an action", detail: "Your rule, and what was learned", value: AppSettings.actionRule.isEmpty ? "Usual" : "Your rule", page: AnyView(ActionSettings()), also: "action items due reminder"),
                Setting(title: "Write follow-ups for me", detail: "When something goes quiet", on: flag({ FollowUps.isOn }, { FollowUps.isOn = $0 }), page: AnyView(FollowUpSettings().environmentObject(store)), also: "email never follow up"),
                Setting(title: "AI model", detail: AppSettings.opusForSummaries && AppSettings.model != .deep ? "Opus writes summaries and answers" : "For briefs, summaries and answers", value: AppSettings.model.name, page: AnyView(ModelSettings()), also: "claude opus sonnet haiku"),
                Setting(title: "AI key", detail: "And how many past meetings it reads", value: Keychain.readAPIKey() != nil ? "Saved" : "Not set", page: AnyView(KeySettings()), also: "claude anthropic past meetings"),
            ])]
        case .voice:
            var rows = [Setting(title: "Voice", detail: "And how fast it talks", value: voice, page: AnyView(VoicePage().environmentObject(store)), also: "speech pace siri alfred jonas")]
            #if os(iOS)
            rows.append(Setting(title: "Read briefs aloud", detail: "Headphones only", on: flag({ AppSettings.speakBriefs }, { AppSettings.speakBriefs = $0 }), page: AnyView(ReadAloudSettings()), also: "voice listen"))
            #endif
            if TubeDrums.canFeel || Demo.isOn { rows.append(Setting(title: "Haptics", detail: "A tap you feel when you finish something", on: flag({ TubeDrums.feelOn }, { TubeDrums.feelOn = $0 }), also: "vibration drums")) }
            return [SettingSection(title: "", rows: rows)]
        case .knows:
            let rules = store.knowHow.notes.count
            return [SettingSection(title: "", rows: [
                Setting(title: "What I follow", detail: "Your people, and how much of each project", value: store.follow.isOn ? "Chosen" : "Everything", page: AnyView(FollowPage(wide: wide).environmentObject(store)), also: "scope follow my people team quiet"),
                Setting(title: "People", detail: "Names, areas, addresses", value: "\(store.people.count)", page: AnyView(PeopleView().environmentObject(store)), also: "team organization email"),
                Setting(title: "Team glossary", detail: look == 0 ? "Terms and what they mean" : "\(look) worth a look", value: "\(store.glossary.count)", page: AnyView(GlossaryView().environmentObject(store)), also: "terms acronyms words"),
                Setting(title: "Projects", detail: "Names, merge, rebuild", value: "\(store.projects.count)", page: AnyView(ProjectsSettings().environmentObject(store)), also: "status pages"),
                Setting(title: "What Jonas has learned", detail: "Your rules and what you like", value: rules == 0 ? nil : "\(rules)", page: AnyView(LearnedView().environmentObject(store)), also: "rules thumbs"),
            ])]
        case .alone:
            let rules = Did.Rule.allCases.map { r in
                Setting(title: r.title, on: flag({ (r == .calendar || r == .repeats || r == .placed || store.isOn(.alone)) && store.work.isOn(r.key, usually: r.usually) }, { v in
                    if v, r != .calendar, !store.isOn(.alone) {
                        // The first one turned on; the others stay off until they're asked for.
                        UndoCenter.shared.together("\(r.title): on") {
                            store.setFeature(.alone, true)
                            for o in Did.Rule.allCases where o != .calendar { store.setSwitch(o.key, o == r, label: o.title) }
                        }
                    } else { store.setSwitch(r.key, v, label: "\(r.title): \(v ? "on" : "off")") }
                }))
            }
            return [SettingSection(title: "JONAS MAY", rows: rules),
                    SettingSection(title: "", rows: [
                        Setting(title: "Pause everything", detail: "Follow-ups, automatic briefs, a brief\u{2019}s first line, and the ones above", on: flag({ store.work.paused }, { store.setSwitch("pause", $0, label: $0 ? "Paused" : "No longer paused") }), also: "stop by itself"),
                        Setting(title: "What it did", detail: "Each one can be undone", value: "\(store.work.did.count)", page: AnyView(FeatureView(feature: .alone).environmentObject(store))),
                    ])]
        }
    }

    private var cue: String {
        let n = SpeakUpCue.nudgeMinutes
        switch (SpeakUpCue.onName, n > 0) {
        case (true, true): return "Your name, or \(n) minutes without a brief"
        case (true, false): return "When your name is said"
        case (false, true): return "After \(n) minutes without a brief"
        case (false, false): return "Your name, or a while without a brief"
        }
    }

    // MARK: Search

    @ViewBuilder private var found: some View {
        let w = words.trimmingCharacters(in: .whitespaces).lowercased()
        let hits = SettingsGroup.allCases.flatMap { g in list(g).flatMap(\.rows).filter { ($0.title + " " + $0.detail + " " + $0.also).lowercased().contains(w) }.map { (g, $0) } }
        if hits.isEmpty { Text("Nothing called \u{201C}\(words)\u{201D}.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) } else {
            card(spacing: 0) {
                ForEach(Array(hits.enumerated()), id: \.element.1.id) { n, h in row(h.1, first: n == 0, group: h.0.rawValue, mark: w) }
            }
            Text("Change it right here, or tap to open its page.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
    }

    // MARK: Pieces

    private func card<C: View>(spacing: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private var chevron: some View { Image(systemName: "chevron.right").font(Theme.icon.weight(.medium)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }

    private func icon(_ s: String) -> some View {
        Image(systemName: s).font(Theme.iconLarge).foregroundStyle(Theme.link).frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.link.opacity(0.1))).accessibilityHidden(true)
    }

    private func names2(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            if !d.isEmpty { Text(d).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ symbol: String, _ t: String, _ d: String, on: Bool = false) -> some View {
        HStack(spacing: 13) { icon(symbol); names2(t, d); chevron }
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background { if on { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.link.opacity(0.1)) } }
            .padding(.horizontal, -12).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func row(_ r: Setting, first: Bool, group: String? = nil, mark: String = "") -> some View {
        if !first { Rectangle().fill(Theme.hairline).frame(height: 1) }
        let under = [group, r.detail.isEmpty || group != nil && !r.detail.contains("only") ? nil : r.detail].compactMap { $0 }.joined(separator: ". ")
        let said = VStack(alignment: .leading, spacing: 1) {
            Text(Self.marked(r.title, mark)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 12) {
            if let on = r.on {
                if let page = r.page { PageLink { Later(make: page) } label: { said.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens its page") } else { said.accessibilityHidden(true) }
                Toggle(r.title, isOn: on).labelsHidden()
            } else if let page = r.page {
                PageLink { Later(make: page) } label: {
                    HStack(spacing: 12) {
                        said
                        if let v = r.value { Text(v).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
                        chevron
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 12).frame(minHeight: 44)
    }

    private static func marked(_ t: String, _ w: String) -> AttributedString {
        var a = AttributedString(t)
        if !w.isEmpty, let r = a.range(of: w, options: .caseInsensitive) { a[r].backgroundColor = Theme.link.opacity(0.2) }
        return a
    }
}

/// A group on iPhone.
private struct GroupPage<Content: View>: View {
    let title: String
    /// Worked out when the page opens, not with the list it's on.
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 12) { content() }.padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 20) }
            .screenBackground().tint(Theme.switchOn).navigationTitle("").inlineTitle()
    }
}

/// What Jonas is connected to, each with its page.
private struct ConnectionsPage: View {
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var sync = CloudSync.shared
    @ObservedObject private var drive = GoogleDrive.shared

    var body: some View {
        DetailPage(title: "Connections") {
            Section {
                PageLink { KeySettings() } label: { LabeledContent("AI key") { Text(Keychain.readAPIKey() != nil ? "Saved" : "Not set") } }
                PageLink { SyncSettings().environmentObject(store) } label: { LabeledContent("iCloud") { Text(sync.status == .on ? "On" : CloudSync.isOn ? "Not available" : "Off") } }
                PageLink { DriveSettings().environmentObject(store) } label: { LabeledContent("Google Drive") { Text(drive.connected && GoogleDrive.isOn ? "Saving" : "Off") } }
                PageLink { RemindersSettings() } label: { LabeledContent("Calendar") { Text(CalendarReminders.shared.hasCalendarAccess ? "Connected" : "Not connected") } }
            }
        }
    }
}

private struct VoicePage: View {
    @EnvironmentObject private var store: MeetingStore
    private var latest: String? {
        store.keptMeetings.sorted { $0.startedAt > $1.startedAt }.lazy.compactMap { m in m.laps.last { !($0.briefData?.what ?? "").isEmpty }?.briefData?.what }.first
    }
    var body: some View { DetailPage(title: "Voice") { WhoSpeaks(); AlfredTest(latest: latest) } }
}

private struct OnePressPage: View {
    var body: some View {
        DetailPage(title: "Record with one press") {
            Section { Text("iPhone 15 Pro and later: Settings, Action Button, Controls, then Jonas. Or press and hold an empty spot in Control Center, tap Add a Control, and find Jonas.") } footer: { Text("It opens Jonas already recording.") }
        }
    }
}

/// Apple's own reports of when the app closed by itself or stopped answering (0.62.1). Sent only when the user shares one.
private struct ReportsPage: View {
    @ObservedObject private var reports = CrashNotes.shared
    var body: some View {
        DetailPage(title: "When Jonas closed by itself") {
            Section {
                ForEach(reports.notes) { n in
                    ShareLink(item: reports.url(n)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.crash ? "It closed by itself" : "It stopped answering").foregroundStyle(Theme.ink)
                            Text("By \(n.at.formatted(date: .abbreviated, time: .shortened)). Tap to send the report").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .onDelete { for i in $0 { reports.remove(reports.notes[i]) } }
            } footer: { Text("A report says where in the app it happened. It has none of your words, meetings or names, and it stays on this \(Platform.deviceWord) until you send it.") }
        }
    }
}
