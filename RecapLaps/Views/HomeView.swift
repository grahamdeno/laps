import SwiftUI

/// The app's first screen: the three places, with recording, following, setup and Settings shown over them.
struct HomeView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var showSettings = false
    @ObservedObject private var startRequest = StartRequest.shared
    @State private var session: MeetingSession?
    @State private var hasKey = Keychain.readAPIKey() != nil
    @AppStorage("setupDone") private var setupDone = false
    @State private var showSetup = false
    @State private var asking = ""
    @State private var askRecord = false
    @State private var startAfterSetup = false
    @State private var showJoin = false
    @State private var joined = false
    /// The meeting another device is recording.
    @State private var showDesk = false
    @State private var sample = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// Tabs on iPhone, a sidebar on iPad and Mac.
    private var isPhone: Bool {
        #if os(iOS)
        return sizeClass == .compact
        #else
        return false
        #endif
    }
    /// Sample screens shown over the places; the others are opened there.
    private static let overHome: Set<String> = ["setup", "settings", "live", "questions", "ask", "topic", "summary", "p-on-mac", "answer", "p-live", "p-long", "p-key", "p-away", "p-asked", "p-more", "p-note", "p-note-open", "p-note-standup", "p-note-after", "p-guess", "p-guess-yes", "p-guess-no", "p-guess-either", "p-guess-past"]

    private func finishSetup() {
        setupDone = true
        Starters.begin()
        hasKey = Keychain.readAPIKey() != nil
        showSetup = false
    }

    enum Route: Hashable { case meeting(UUID) }

    /// Pages that open over others, for the pictures.
    @ViewBuilder private var samples: some View {
        if Demo.screen == "peoplebook" { NavigationStack { PeopleView() } }
        else if Demo.screen == "addpeople" { AddPeopleSheet(invite: { _ in }) }
        else if let a = Demo.scheduled(store) { ScheduleSheet(item: a, meetingID: Demo.pastID) }
    }

    var body: some View {
        PlacesView(phone: isPhone, hasKey: hasKey, record: { session = MeetingSession(store: store) }, follow: { showJoin = true },
                   settings: { showSettings = true }, settled: { hasKey = Keychain.readAPIKey() != nil })
            .onChange(of: session != nil) { _, on in if on { AskAnywhere.shared.open = false } }
            // No keys while something is shown over it (Fable, 0.8.5).
            .disabled(session != nil || showSettings || showJoin || showDesk || showSetup)
        .tint(Theme.accentText)
        .sheet(isPresented: $showSettings, onDismiss: { hasKey = Keychain.readAPIKey() != nil }) {
            SettingsView().environmentObject(store).sheetStyle()
        }
        .onChange(of: startRequest.title) { _, title in
            guard let title else { return }
            // Asked for while one records: dropped, never started later by itself (0.72).
            startRequest.title = nil
            guard session == nil else { return }
            session = MeetingSession(store: store, title: title)
        }
        .onChange(of: startRequest.ask, initial: true) { _, title in
            guard let title else { return }
            startRequest.ask = nil
            guard session == nil, !showSetup else { return }
            // A question can't show over another sheet, so that goes first.
            let covered = showSettings || showJoin
            showSettings = false
            showJoin = false
            Task {
                if covered { try? await Task.sleep(nanoseconds: 700_000_000) }
                if session == nil { asking = title; askRecord = true }
            }
        }
        // From a meeting's reminder (0.73, his ask): start it, or not.
        .alert("Record \(asking)?", isPresented: $askRecord) {
            Button("Start recording") { session = MeetingSession(store: store, title: asking) }.keyboardShortcut(.defaultAction)
            Button("Not now", role: .cancel) {}
        } message: { Text("Nothing is being recorded yet.") }
        .onChange(of: showSetup) { _, on in
            // Once the first screen has gone, so one cover doesn't fight the other.
            guard !on, startAfterSetup else { return }
            startAfterSetup = false
            Task {
                try? await Task.sleep(nanoseconds: 700_000_000)
                if session == nil { session = MeetingSession(store: store) }
            }
        }
        .onChange(of: session != nil) { _, on in if !on { hasKey = Keychain.readAPIKey() != nil } }
        .sheet(isPresented: $sample) { samples.environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showJoin, onDismiss: { if joined { joined = false; showDesk = true } }) {
            JoinSheet { joined = true; showJoin = false }.sheetStyle().presentationDetents([.medium, .large])
                #if os(macOS)
                .frame(width: 480, height: 440)
                #endif
        }
        .coverOrSheet(isPresented: $showDesk) {
            CompanionView().environmentObject(store)
                #if os(macOS)
                // The meeting desk needs this width; at a sheet's usual size a Mac got the iPhone's layout (0.73).
                .frame(minWidth: 980, minHeight: 720)
                #endif
        }
        .coverOrSheet(isPresented: $showSetup) {
            SetupView(record: { finishSetup(); startAfterSetup = true }, look: finishSetup)
            .environmentObject(store).clockOnDark()
        }
        .onAppear {
            if Demo.isOn {
                switch Demo.screen {
                case "setup": showSetup = true
                case "settings": showSettings = true
                case "p-join": showJoin = true
                case "p-desk", "p-left", "p-note-desk":
                    // As if the user's iPhone were recording.
                    Task {
                        let s = MeetingSession(store: store)
                        _ = await s.start()
                        s.addNote("Ask Dana about the form")
                        s.makeAction(fromNote: "Ask Dana about the form")
                        DeviceLink.shared.pretend(s, left: Demo.screen == "p-left")
                        showDesk = true
                    }
                case "p-askrecord": startRequest.ask = "Orion sync"
                case "schedule", "peoplebook", "addpeople": sample = true
                case let s where Self.overHome.contains(s): session = MeetingSession(store: store)
                default: break
                }
                return
            }
            // One press to record (0.22), also when it was pressed before this screen was up.
            RecordMeetingIntent.action = {
                guard session == nil, !showSetup else { return }
                showSettings = false
                showJoin = false
                showDesk = false
                store.used(Feature.record.rawValue)
                if store.isOn(.record) { session = MeetingSession(store: store) }
            }
            if RecordMeetingIntent.waiting { RecordMeetingIntent.waiting = false; RecordMeetingIntent.action?() }
            // First run only: anyone with a key or meetings already set up the app before 0.2.1.
            if !setupDone {
                if hasKey || !store.meetings.isEmpty { setupDone = true } else { showSetup = true }
            }
            if let title = startRequest.title, session == nil {
                startRequest.title = nil
                session = MeetingSession(store: store, title: title)
            }
        }
        .coverOrSheet(item: $session) { s in
            LiveMeetingView(session: s, transcriber: s.transcriber).environmentObject(store).clockOnDark()
        }
    }
}

/// A very short recording just moved to Recently Deleted, with Undo for 6 seconds (0.8.1). On the iPhone's Home
/// and on the iPad and Mac desk (0.8.5).
struct PutAsideUndo: View {
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
    if let aside = store.recentlyPutAside {
            UndoNotice(text: "Very short recording moved to Recently Deleted") {
                store.restore(aside)
                store.recentlyPutAside = nil
                SummaryQueue.add(aside)
                SummaryQueue.resume(store: store)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: aside) {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if store.recentlyPutAside == aside { store.recentlyPutAside = nil }
            }
        }
    }
}

extension MeetingSession: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// The meeting on now or next from the calendar, and what happened last time in a meeting with the same name.
struct NextMeetingCard: View {
    @EnvironmentObject private var store: MeetingStore
    let now: Date

    var body: some View {
        if let next = CalendarReminders.shared.upcomingMeeting(now: now) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.when(next, now: now)).sectionLabel()
                    Text(next.title).font(Theme.title()).foregroundStyle(Theme.ink)
                    Text(Self.detail(next)).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                if let last = store.lastMeeting(named: next.title), let summary = last.summary {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Last time in \(next.title)").sectionLabel()
                        Text(Self.firstSentences(summary)).font(Theme.callout).foregroundStyle(Theme.ink)
                        let open = (last.actions ?? []).filter { !$0.done }.count
                        if open > 0 {
                            Text(open == 1 ? "1 action still open" : "\(open) actions still open")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        }
    }

    static func when(_ m: UpcomingMeeting, now: Date) -> String {
        let mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
        if mins <= 0 { return "On now" }
        if mins < 60 { return "Next meeting · in \(mins) min" }
        let f = DateFormatter()
        f.timeStyle = .short
        return "Next meeting · \(f.string(from: m.start))"
    }

    static func detail(_ m: UpcomingMeeting) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        var parts = [m.end.map { "\(f.string(from: m.start)) to \(f.string(from: $0))" } ?? f.string(from: m.start)]
        if m.people > 0 { parts.append(m.people == 1 ? "1 other person" : "\(m.people) other people") }
        return parts.joined(separator: " · ")
    }

    /// The first two sentences of a summary, so the card stays short.
    static func firstSentences(_ text: String, count: Int = 2) -> String {
        var out = "", n = 0
        for ch in text {
            out.append(ch)
            if ".!?".contains(ch) { n += 1; if n == count { break } }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A past meeting on the home screen: when, what it was, and what's still yours to do.
struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let g = meeting.given { Image(systemName: g.kind.symbol).font(Theme.caption).foregroundStyle(Theme.link).accessibilityLabel(g.kind.word) }
                Text(when).font(Theme.Pic.label).foregroundStyle(Theme.inkSecondary)
            }
            Text(meeting.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            if let summary = meeting.summary {
                Text(NextMeetingCard.firstSentences(summary, count: 1).replacingOccurrences(of: #"(?m)^\s*[-•]\s*"#, with: "", options: .regularExpression))
                    .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            }
            Text(actions).font(Theme.Pic.sub).foregroundStyle(open > 0 ? Theme.accentText : Theme.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var open: Int { (meeting.actions ?? []).filter { !$0.done }.count }

    private var when: String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(meeting.startedAt) ? "'Today' h:mm a" : "EEE MMM d, h:mm a"
        return f.string(from: meeting.startedAt) + (meeting.endedAt == nil ? " · not ended" : "")
    }

    private var actions: String {
        open == 0 ? "No open actions" : (open == 1 ? "1 open action" : "\(open) open actions")
    }
}

extension View {
    /// A screen that's always dark keeps the clock and battery light, also with the light look (0.34).
    @ViewBuilder func clockOnDark() -> some View {
        #if os(iOS)
        preferredColorScheme(.dark)
        #else
        self
        #endif
    }
}
