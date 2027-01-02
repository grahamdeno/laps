import ImageIO
import SwiftUI

/// Demo mode, for the screenshot run only (launch argument -demo). Seeds sample meetings in a temporary folder,
/// opens one screen (-demoScreen live, questions, ask, topic, meeting, summary, settings, setup, home, status, report), never starts
/// the microphone, never calls Claude, and never touches iCloud, the calendar or the user's real meetings.
enum Demo {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    static var screen: String { UserDefaults.standard.string(forKey: "demoScreen") ?? "home" }
    /// The status page opens its report sheet (screenshot run only).
    @MainActor static var openReport = false
    static let heard = "…the login page just loops back, and nobody on the team can get in."

    /// One made-up meeting: 25 minutes away for the brief's picture, otherwise later in the day.
    static func today(_ now: Date) -> [UpcomingMeeting] {
        if screen == "p-nocalendar" { return [] }
        if screen.hasPrefix("p-") {
            if screen == "p-note-agenda" { return [UpcomingMeeting(title: "Change board", start: noteStart, end: nil, people: 3, attendees: ["Ravi Shah", "Dana Reyes"])] }
            guard screen != "p-ended", screen != "p-none" else { return [] }
            let cal = Calendar.current
            if screen.hasPrefix("p-matter") {
                func at(_ h: Double, _ t: String, _ who: [String]) -> UpcomingMeeting { UpcomingMeeting(title: t, start: now.addingTimeInterval(h * 3600), end: now.addingTimeInterval(h * 3600 + 1800), people: 3, attendees: who) }
                if screen == "p-matter-before" { return [at(0.15, "Orion sync", ["Ravi Shah", "Priya Shah"]), at(3, "Vega sync", ["Kim Park", "Marcus Lee"])] }
                let first = at(moment == .morning ? 1 : -1, "Orion sync", ["Ravi Shah", "Priya Shah"]), third = at(moment == .evening ? -2 : 5.5, "Lyra review", ["Dana Reyes"])
                return moment == .evening ? [first, third] : [first, at(3, "Vega sync", ["Kim Park", "Marcus Lee"]), third]
            }
            if screen.hasPrefix("p-day") {
                // A full day: eight left, or the first one just started.
                let first = screen == "p-day-end" ? now.addingTimeInterval(-240) : cal.date(bySettingHour: 9, minute: 0, second: 0, of: now.addingTimeInterval(86_400)) ?? now
                let day: [(Double, String)] = [(0, "Orion sync"), (30, "Lyra standup"), (60, "Vega planning"), (90, "Design review"), (120, "Security check-in"), (240, "Orion data review"), (270, "Lyra demo prep"), (360, "Weekly leads")]
                return day.map { UpcomingMeeting(title: $0.1, start: first.addingTimeInterval($0.0 * 60), end: nil, people: 3, attendees: ["Ravi Shah", "Priya Shah", "Marcus Lee"]) }
            }
            let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
            return [UpcomingMeeting(title: "Orion sync", start: nine > now ? nine : nine.addingTimeInterval(86_400), end: nil, people: 3, attendees: screen == "p-ready" ? ["Ravi Shah", "Priya Shah"] : ["Ravi Shah", "Priya Shah", "Marcus Lee"])]
        }
        let soon = UserDefaults.standard.bool(forKey: "demoSoon") || screen == "brief"
        return [UpcomingMeeting(title: "Sprint review · ORION", start: now.addingTimeInterval(soon ? 25 * 60 : 3 * 3600), end: nil, people: 3,
                                attendees: ["Ravi S.", "Priya Shah", "Marcus Lee"])]
    }

    /// The part of the day a picture is of.
    static var moment: DayMoment? {
        guard screen.hasPrefix("p-matter") else { return nil }
        return screen.hasSuffix("between") ? .between : screen.hasSuffix("evening") ? .evening : .morning
    }

    /// Tomorrow's first meeting, for the evening's picture.
    static func tomorrow(_ now: Date) -> UpcomingMeeting? {
        let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: now.addingTimeInterval(86_400)) ?? now
        return screen.hasPrefix("p-matter") ? UpcomingMeeting(title: "Orion sync", start: nine, end: nil, people: 3, attendees: ["Ravi Shah", "Priya Shah"]) : nil
    }

    static func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("RecapLapsDemo", isDirectory: true)
    }

    /// Nothing to undo at the start: nobody has done anything yet.
    @MainActor
    static func fresh() -> MeetingStore {
        let s = store()
        UndoCenter.shared.startFresh()
        if screen.hasPrefix("p-day") {
            for (t, aside) in [("Done: send the agenda", false), ("Done: book the training room", false), ("For Monday: ask legal for a date", true)] {
                TodayLog.shared.did(t, leaving: aside ? ("demo", Date()) : nil) { UndoCenter.shared.record(t) {} }
            }
            UndoCenter.shared.hide()
        }
        if ["p-day", "p-day-open", "p-none"].contains(screen) {
            TellLater.shared.add(TellAfter.people([.moved(title: "Cutover", from: nil, to: Date().addingTimeInterval(20 * 86_400), who: ["Ravi Shah", "Dana Reyes", "Priya Shah"], project: "Orion")], isMe: { _ in false }))
        }
        return s
    }

    /// A fresh store with sample meetings. Each launch starts clean.
    @MainActor
    static func store() -> MeetingStore {
        let dir = directory()
        try? FileManager.default.removeItem(at: dir)
        let store = MeetingStore(directory: dir)
        if screen.hasPrefix("p-") { seedPicture(store); if explains { seedExplain(store) }; return store }
        for m in pastMeetings() { store.save(m) }
        store.addTerms([
            GlossaryTerm(term: "SSO", meaning: "Single sign-on, one login for every work app", checked: true),
            GlossaryTerm(term: "CAB", meaning: "Change Advisory Board, which approves changes"),
            GlossaryTerm(term: "Cutover", meaning: "The moment the app switches to the new system", addedFrom: "Sprint review, Dec 18"),
        ])
        store.setPeople([Person(name: "Ravi S.", role: "Database lead"), Person(name: "Priya", role: "Scrum Master")])
        // Functional areas, one of them empty, and what someone covers (0.10).
        store.saveOrg(OrgDraft(areas: [
            FunctionalArea(name: "Security", lead: "Marcus Lee", members: ["Owen Clark"]),
            FunctionalArea(name: "Database", lead: "Ravi S.", members: []),
            FunctionalArea(name: "Training", lead: nil, members: [])]))
        store.setCover("Owen Clark", area: "Security", project: "ORION", true)
        store.saveNote(StandingNote(text: "Bring security in before the design review, not after.", scope: .area, about: "Security"))
        store.saveProject(projectStatus())
        // A second page with one risk, so the risk bars can be compared, and one discussion (0.9.8).
        store.saveProject(StatusBook.apply(
            StatusBook.Update(level: .onTrack, note: "Search is being tuned.", changes: [
                .init(action: .add, ref: nil, kind: .risk, text: "Vendor demo may move again", heard: nil)], gaps: ["When is the vendor demo?"]),
            to: ProjectStatus(name: "BEACON", updatedAt: Date()), meetingID: UUID(), meetingTitle: "BEACON standup", date: Date()))
        if screen == "tasks", var p = store.project(named: "ORION") {
            p.gaps += ["Does security need to see the copy first?", "Is the holiday cover agreed?", "How many records need cleaning?", "Where do the training notes go?",
                       "Who tells the help desk?", "Is there a spare laptop for the demo?", "Which reports can be retired?"]
            store.saveProject(p)
        }
        if ["tracks", "productarea", "who", "team"].contains(screen) { seedAreas(store) }
        if ["teamupdate", "personupdate"].contains(screen) {
            seedAreas(store)
            UserDefaults.standard.set(screen == "teamupdate" ? "Team" : "Person", forKey: "updateView")
            UserDefaults.standard.set(screen == "teamupdate" ? "" : Subject.key("Operations"), forKey: "updateTeam")
        }
        if ["mergecard", "manycards", "risktalk"].contains(screen) { seedChanges(store) }
        if ["followups", "quiet"].contains(screen) { seedQuiet(store) }
        if ["slides", "onepage", "story", "practice"].contains(screen) { seedMade(store) }
        if screen.hasPrefix("job") || screen == "features" { seedJobs(store) }
        if ["triage", "triagenoplan", "piplan"].contains(screen) { seedTriage(store) }
        if ["cleanrisks", "notrisk"].contains(screen) { seedRiskCheck(store) }
        if screen == "thread" { seedThread(store) }
        if screen.hasPrefix("asking") { seedAsking(store) }
        if ["checks", "learned", "history"].contains(screen) { seedLearned(store) }
        if screen == "schedule" || screen == "peoplebook" || screen == "addpeople" { seedPeople(store) }
        if ["across", "maps", "orgmap", "processmap", "jiraplan", "jirareview", "jirasend"].contains(screen) { seedNewPages(store) }
        if screen == "jirasend" {
            var dates: [String: Date] = [:]
            for (i, k) in ["LYRA-20", "LYRA-21", "LYRA-22", "LYRA-23"].enumerated() { dates[k] = Date().addingTimeInterval(Double(20 + i * 7) * 86_400) }
            store.jiraDates(dates)
        }
        if screen == "projects" || screen == "who" {
            var n = Meeting.new(startedAt: Date().addingTimeInterval(-3 * 86_400))
            n.title = "Reporting catch-up"
            n.endedAt = n.startedAt.addingTimeInterval(900)
            n.summary = "- A new report was asked for"
            n.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["VEGA reports"])
            store.save(n)
        }
        var talk = Discussion(scope: .project("ORION"))
        talk.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Where does ORION stand?",
                                      answer: "**At risk.** The copy test failed, so the cutover moved to Jan 9.\n\nThe new date still needs CAB approval.")]
        store.saveDiscussion(talk)
        return store
    }

    /// The approved picture's own sample data (0.31), so a screen can be laid beside its drawing: Orion in trouble, Lyra and Vega fine. All made up.
    @MainActor
    static func seedPicture(_ store: MeetingStore) {
        let day: TimeInterval = 86_400, now = Date(), cal = Calendar.current
        if screen == "p-first" {
            var m = Meeting.new(startedAt: now.addingTimeInterval(-3600))
            m.title = "Your meeting"
            m.endedAt = now.addingTimeInterval(-1800)
            m.summary = "- The date is still open"
            store.save(m)
            return
        }
        let short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        func back(_ weekday: Int) -> Date { cal.nextDate(after: now, matching: DateComponents(hour: 12, weekday: weekday), matchingPolicy: .nextTime, direction: .backward) ?? now }
        store.setPeople([Person(name: "Ravi Shah", role: "Leads Database"), Person(name: "Kim Park", role: "Database"), Person(name: "Marcus Lee", role: "Leads Security"),
                         Person(name: "Owen Clark", role: "Security"), Person(name: "Priya Shah", role: "Leads Testing"), Person(name: "Dana Reyes", role: ""), Person(name: "Sam Ortiz", role: "")])
        store.saveOrg(OrgDraft(areas: [FunctionalArea(name: "Database", lead: "Ravi Shah", members: ["Kim Park"]), FunctionalArea(name: "Security", lead: "Marcus Lee", members: ["Owen Clark"]),
                                       FunctionalArea(name: "Testing", lead: "Priya Shah", members: [])]))
        for (n, e) in [("Ravi Shah", "ravi@example.com"), ("Priya Shah", "priya@example.com")] { _ = store.setAddress(e, for: n) }
        func page(_ name: String, _ level: ProjectStatus.Level, _ note: String, _ changes: [StatusBook.Update.Change], gaps: [String] = []) {
            var s = StatusBook.apply(StatusBook.Update(level: level, note: note, changes: changes, gaps: gaps), to: ProjectStatus(name: name, updatedAt: now),
                                     meetingID: UUID(), meetingTitle: "\(name) sync", date: now.addingTimeInterval(-3 * day))
            for p in s.proposals { s = StatusBook.confirm(p.id, in: s) }
            s.proposals.removeAll()
            for i in s.items.indices where s.items[i].kind == .milestone && !s.items[i].text.hasPrefix("Train") { s.items[i].roamOwner = "Ravi Shah" }
            // The cutover moved a week, except where the picture shows it before that.
            if !["p-today", "p-none", "p-day", "p-day-open", "p-day-end", "p-ended", "p-projects", "p-ranked", "p-ordering", "p-rankedday", "p-ready", "p-tell"].contains(screen), let i = s.items.firstIndex(where: { $0.text.hasPrefix("Cutover") }) { s.items[i].previousText = "Cutover \(now.addingTimeInterval(13 * day).formatted(short))" }
            if screen == "p-share", name == "Orion", let i = s.items.firstIndex(where: { $0.text.hasPrefix("Train") }) {
                s.items[i].confirmed = false
                s.note = "The copy test failed, so the cutover moves one week, to \(now.addingTimeInterval(20 * day).formatted(.dateTime.month(.wide).day()))."
                s.items.append(.init(id: UUID(), kind: .ask, text: "approval for the new date by Friday", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now))
            }
            if screen.hasPrefix("p-follow"), name != "Orion" { s.follow = name == "Lyra" ? "people" : "nothing" }
            for g in gaps where g.contains("copy test") { s.gapWhys[MeetingLibrary.key(g)] = "Ravi said the copy test failed once already. The cutover on Friday depends on it." }
            for g in gaps { s.gapAreas[MeetingLibrary.key(g)] = Subject.key(g.contains("downtime") || g.contains("approves") ? "Security" : "Database") }
            store.saveProject(s)
        }
        func milestone(_ t: String, _ days: Double) -> StatusBook.Update.Change {
            .init(action: .add, ref: nil, kind: .milestone, text: "\(t) \(now.addingTimeInterval(days * day).formatted(short))", heard: nil)
        }
        let ended = screen == "p-ended" || screen == "p-day-end"
        defer { pictureChanges(store, now) }
        defer { if screen.hasPrefix("p-sprint") { seedSprint(store, now) } }
        defer { if screen.hasPrefix("p-matter") { seedDay(store, now) }; if screen.hasPrefix("p-decision") || screen.hasPrefix("p-meetings") { seedDecisions(store, now) }; if isSheet { seedSheet(store, now) } }
        defer { if ["p-guess-past", "p-unnamed", "p-teams-voices"].contains(screen) { seedVoices(store, now) } }
        defer {
            // Old meetings with things nobody has said since (0.59).
            if screen.hasPrefix("p-quiet") {
                for (title, ago, list, owner) in [("Orion sync", 78.0, ["Book the room for the demo", "Ask legal for the old contract", "Print the badges"], "Dana Reyes"), ("Lyra planning", 85, ["Compare the two vendors", "Draft the poster"], "Kim Park"),
                                                  ("Vega review", 92, ["Move the old photos", "Count the spare laptops", "Write the visitor list"], "Ravi Shah"), ("Orion kickoff", 99, ["Choose a logo"], "Dana Reyes"), ("Lyra kickoff", 104, ["Order the banner"], "Kim Park")] {
                    var m = Meeting.new(startedAt: now.addingTimeInterval(-ago * day)); m.title = title; m.endedAt = m.startedAt.addingTimeInterval(1800); m.summary = "- \(title)"
                    m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: [title.components(separatedBy: " ")[0]])
                    m.actions = list.map { ActionItem(id: UUID(), text: $0, done: false, owner: owner) }
                    store.save(m)
                }
                Closer.shared.pretend(CloseOut())
                if screen == "p-quiet-after" { store.setAside(store.goneQuiet().groups.flatMap(\.things)) }
            }
        }
        defer { if screen == "p-voices" { var m = pictureLive(); m.endedAt = now; m.summary = "- Orion waits on test access"; m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion"]); store.save(m) } }
        // Worked through, and nothing needs the user (0.62).
        defer { if screen == "p-none" { store.changeWork { var r = DayRun(); r.madeAt = now.addingTimeInterval(-600); $0.days = [r] } } }
        defer { if screen.hasPrefix("p-jirafix") { seedFixes(store, now) }; if screen == "p-ticket" { seedTicket(store, now) } }
        defer { if screen.hasPrefix("p-push") { seedPush(store, now) } }
        defer { if ["p-planning", "p-team"].contains(screen) { seedPlanning(store, now) } }
        defer { if ["p-started", "p-startedday", "p-close", "p-closing", "p-tojira", "p-report", "p-reported", "p-planned", "p-reports", "p-recipe", "p-filed", "p-day-reports"].contains(screen) { seedStarted(store, now) } }
        page("Orion", .atRisk, "The copy test is late and holds up the cutover.", [milestone("Cutover", ["p-today", "p-none", "p-day", "p-day-open", "p-day-end", "p-ended", "p-projects", "p-ranked", "p-ordering", "p-rankedday", "p-ready", "p-tell"].contains(screen) ? 13 : 20), .init(action: .add, ref: nil, kind: .milestone, text: "Rerun the copy test", heard: nil),
                                                                                                milestone("Train the sites", 24), .init(action: .add, ref: nil, kind: .risk, text: "One database admin", heard: nil)],
             gaps: ended ? [] : screen == "p-long" ? ["How much of the sign-in setup does the test copy need: only running with its database, or set up like the others but without the handover? This depends on the change request, which Marcus reviews on Monday", "Is Priya\u{2019}s access problem a missing license?", "What is in the security notice from Dana, and does it need any changes before we move?", "Should the setup scripts move into the new tool now, or should the team wait for the vendor to improve support for scripting?", "Who approves it?"] : screen == "p-live" || screen == "p-desk" || screen == "p-away" || screen == "p-asked" ? ["Who approves it?"] : ["Did the copy test pass?", "Is two hours of downtime fine?"])
        if screen == "p-ask" {
            var d = Discussion(scope: .project("Orion"))
            d.turns = [Discussion.Turn(id: UUID(), askedAt: now, question: "Why did this move?",
                                       answer: "**The copy test failed.** Ravi asked for a week to rerun it.\n\n> \u{201C}We need one more week to be safe.\u{201D}\n> Ravi, Orion sync, 9:09")]
            store.saveDiscussion(d)
        }
        page("Lyra", .onTrack, "Demo on Friday.", [milestone("Demo", 5)])
        page("Vega", .onTrack, "Nothing in the way.", [milestone("Pilot", 24)])
        if ["p-ranked", "p-ordering", "p-rankedday"].contains(screen) {
            store.saveRankingQuietly({ var r = store.ranking; r.projects = ["Orion", "Vega", "Lyra"]; return r }())
            if var l = store.project(named: "Lyra") {
                for (t, who) in [("The room may fall through", "Priya Shah"), ("The slides are late", "Dana Reyes")] {
                    l.items.append(.init(id: UUID(), kind: .risk, text: t, heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roam: "owned", roamOwner: who))
                }
                store.saveProject(l)
            }
        }
        defer {
            if screen == "p-ranked", let m = store.meetings.first(where: { $0.title == "Orion sync" }) {
                store.saveRankingQuietly({ var r = store.ranking; r.heard = [.init(id: UUID(), project: "Lyra", place: 2, said: "Lyra comes before Vega now.", meetingID: m.id, at: now)]; return r }())
            }
        }
        for (n, name) in ["Orion", "Lyra", "Vega"].enumerated() {
            for (k, ago) in [18.0, 11.0].enumerated() {
                var m = Meeting.new(startedAt: now.addingTimeInterval(-(ago + Double(n) * 0.1) * day))
                m.title = "\(name) sync"
                m.endedAt = m.startedAt.addingTimeInterval(1800)
                m.summary = "- \(name) moved along"
                m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: [name])
                if screen.hasPrefix("p-follow") || ["p-close", "p-tojira", "p-work", "p-action", "p-person", "p-people", "p-front", "p-between", "p-everyone", "p-goesby", "p-projects", "p-ranked", "p-ordering"].contains(screen), k == 0 { m.actions = pictureWork(name, now) }
                else if n == 0, k == 0, !ended {
                    m.actions = [ActionItem(id: UUID(), text: "Send Priya the vendor list", done: false, due: back(2).formatted(short), mine: true),
                                 ActionItem(id: UUID(), text: "Write the rollback plan", done: false, owner: "Ravi Shah", due: back(5).formatted(short))]
                }
                store.save(m)
            }
        }
    }

    // MARK: Today, worked through (0.49)

    /// The approved drawing's own story, all made up.
    /// An action talked through, and what to ask one person (0.50). All made up.
    static var isSheet: Bool { screen.hasPrefix("p-sheet") || screen.hasPrefix("p-askperson") }
    @MainActor private static func seedSheet(_ store: MeetingStore, _ now: Date) {
        store.importJira([JiraItem(key: "ORION-44", summary: "Rollback plan", type: "Story", status: "To Do")], source: "Sample")
        guard let m = store.keptMeetings.first(where: { $0.title == "Orion sync" && !($0.actions ?? []).isEmpty }), let mine = m.actions?.first(where: { $0.mine == true }), let his = m.actions?.first(where: { $0.mine != true }) else { return }
        func on(_ n: Int) -> String { JiraBook.dayText(BackPlan.workday(now, n, .current)) }
        var a = TalkSheet(id: mine.id, meetingID: m.id, project: "Orion", title: mine.text)
        a.known = [.init(text: "It must work before the cutover", from: "Orion sync, Monday"), .init(text: "Kim did the last one", from: "Vega sync, December 9")]
        a.open = [.init(text: "We go back the same day", why: "Nobody has said it", who: "Ravi Shah", assumed: true), .init(text: "Who decides to go back?", who: "Marcus Lee"), .init(text: "How long does going back take?", why: "The plan can\u{2019}t be written without it", who: "Ravi Shah")]
        a.days = [.init(date: on(9), text: "Rollback plan written", note: "Your date"), .init(date: on(14), text: "Cutover", note: "Waits on this")]
        a.doneWhen = ["Marcus agrees who decides", "Kim has practiced it once"]
        a.edits = [.init(act: "set", key: "ORION-44", field: JiraBook.targetEnd, to: on(9))]
        a.talk = [.init(jonas: "Two things are known, and the time it takes isn\u{2019}t.", ask: "What would make you say go back? A failed copy, or something else?", answers: ["A failed copy", "No sign-in"], at: now.addingTimeInterval(-300)),
                  .init(you: "If people can\u{2019}t sign in for an hour", jonas: "Then the plan needs someone watching sign-in that day. I put that under What done looks like.", ask: "Who decides when the hour is up?", answers: ["Marcus", "Me"], added: ["Done when: Someone watches sign-in on the day"], at: now.addingTimeInterval(-60))]
        a.doneWhen.append("Someone watches sign-in on the day")
        var b = TalkSheet(id: his.id, meetingID: m.id, project: "Orion", title: his.text)
        b.known = [.init(text: "The first run failed", from: "Orion sync, Monday")]
        b.open = [.init(text: "Did the second run finish?", why: "He said it would by Monday", who: "Ravi Shah")]
        a.meetings = [m.id]; b.meetings = [m.id]
        store.keepSheets([a, b])
        guard screen == "p-askperson-after" else { return }
        store.changeWork { w in
            w.answers = [HeardAnswer(meetingID: m.id, meetingTitle: "Orion sync", question: "How long does going back take?", project: "Orion", answered: true, answer: "Going back takes about 4 hours", quote: "Four hours if we start before noon"),
                         HeardAnswer(meetingID: m.id, meetingTitle: "Orion sync", question: "Did the second run finish?", project: "Orion", answered: true, answer: "The second run finished", quote: "It passed this morning"),
                         HeardAnswer(meetingID: m.id, meetingTitle: "Orion sync", question: "We go back the same day", project: "Orion", answered: false)]
        }
    }

    /// The evening's made-up story.
    @MainActor private static func story(_ meeting: UUID, _ now: Date) -> DayStory {
        func l(_ t: String, _ said: String, _ from: String = "Orion sync") -> DayStory.Line { .init(text: t, sources: [.init(said: said, from: from, meeting: from == "Orion sync" ? meeting : nil)]) }
        var s = DayStory(id: MeetingStore.storyDay(now), meetings: [meeting])
        s.parts = [
            .init(project: "Orion", lead: l("Orion can\u{2019}t move over until a copy test passes, and today was about finding out why the first one failed.", "The copy test failed. Ravi Shah is looking at why."),
                  paragraphs: [[l("Ravi Shah found the step that takes too long and is changing it.", "Ravi: the copy step is slow, I\u{2019}m changing it."), l("You wrote the note to leaders about the new date.", "Drafted: Orion\u{2019}s cutover moves.", "I wrote this for you, 2:10 PM"), l("Priya Shah runs the second test tomorrow.", "Priya: second test tomorrow morning.")]],
                  watch: l("leaders still have the old cutover date.", "Not answered: who tells leaders the date moved?")),
            .init(project: "Vega", lead: l("Vega\u{2019}s test still stands, but nobody has asked for access.", "The test needs access that nobody has asked for.", "Vega\u{2019}s page"), paragraphs: [[l("Marcus Lee approves it once someone asks.", "Marcus approves Vega\u{2019}s data.", "Vega\u{2019}s page")]], watch: nil),
        ]
        s.worth = [.init(kind: "differs", title: "Two meetings gave different dates", text: "For Orion\u{2019}s cutover, the Orion sync said January 27. The Vega sync said January 21.", who: "Ravi Shah", ask: "is Orion\u{2019}s cutover January 27 or January 21?"),
                   .init(kind: "term", title: "dry run", text: "Practicing the whole move without changing anything real. It matters because the cutover can\u{2019}t be planned until one works.")]
        return s
    }

    @MainActor private static func seedDay(_ store: MeetingStore, _ now: Date) {
        func d(_ n: Int) -> Date { BackPlan.workday(now, n, .current) }
        func word(_ x: Date) -> String { x.formatted(.dateTime.month(.wide).day()) }
        var t = JiraItem(key: "ORION-31", summary: "Copy test", type: "Story", status: "To Do"); t.sprint = "Sprint 5"; t.targetEnd = now.addingTimeInterval(13 * 86_400)
        store.importJira([t, JiraItem(key: "ORION-40", summary: "Copy step is slow", type: "Story", status: "To Do")], source: "Sample")
        guard let orion = store.project(named: "Orion"), let cut = orion.open(.milestone).first(where: { $0.text.hasPrefix("Cutover") }), let m = store.keptMeetings.first(where: { $0.title == "Orion sync" && !($0.actions ?? []).isEmpty }),
              let mine = m.actions?.first(where: { $0.mine == true }), let his = m.actions?.first(where: { $0.mine != true }) else { return }
        if var v = store.project(named: "Vega") { v.gaps = ["Can testing start without real data?"]; v.gapAreas = [MeetingLibrary.key(v.gaps[0]): Subject.key("Database")]; v.level = .atRisk; v.note = "The test needs access that nobody has asked for."; store.saveProject(v) }
        let evening = moment == .evening
        // What's due, said on Today itself in the evening (0.68).
        if screen == "p-matter-due-evening", var x = store.keptMeetings.first(where: { $0.id == m.id }) {
            let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
            x.actions = (x.actions ?? []) + [ActionItem(id: UUID(), text: "Ask Marcus Lee whether the test access is approved", done: false, due: now.formatted(f), mine: true, project: "Vega"),
                                             ActionItem(id: UUID(), text: "Write the agenda for the planning day", done: false, due: BackPlan.workday(now, -1, .current).formatted(f), mine: true, project: "Orion")]
            store.save(x)
        }
        var a = Matter(id: "", project: "Orion", title: "Pick a new cutover date for Orion", line: "The copy test failed, so the date can\u{2019}t hold.")
        a.check = "Leaders still have the old Orion date"
        a.refs = [.init(kind: "date", id: cut.id.uuidString, project: "Orion", was: cut.text), .init(kind: "ticket", id: "ORION-31", project: "Orion", was: "Copy test")]
        a.choices = [.init(label: word(d(18)), why: "The data team is free, and Vega\u{2019}s test stays where it is.", date: JiraBook.dayText(d(18)), best: true), .init(label: word(d(14)), why: "The data team is busy with Vega\u{2019}s test.", date: JiraBook.dayText(d(14)))]
        a.unknown = "did the second copy test pass?"; a.askWho = "Priya Shah"; a.minutes = 3
        a.how = [.init(label: "HEARD", text: "\u{201C}The copy test failed\u{201D}", from: "Ravi, Orion sync", meeting: m.id), .init(label: "THE TICKET", text: "Copy test", from: "Jira still has the old date"),
                 .init(label: "THE PLAN", text: "The new system, objective 2", from: "Moves into the next sprint"), .init(label: "WHAT IT TOUCHES", text: "Vega\u{2019}s test", from: "Both need the data team"), .init(label: "NOT SURE YET", text: "Did the second copy test pass?", from: "Priya would know")]
        a.tell = [.init(who: "Leaders", words: "Orion\u{2019}s cutover is now {date}. The first copy test failed. Vega\u{2019}s test dates don\u{2019}t change.")]
        a.same = .init(ref: .init(kind: "ticket", id: "ORION-40", project: "Orion", was: ""), title: "Copy step is slow", why: "Both are about the copy taking too long.")
        a.team = ["In Sprint 5, PI objective 2"]
        var b = Matter(id: "", project: "Orion", title: "Send Priya the vendor list", line: "She\u{2019}s waiting for it. The message is written.")
        b.check = "Did you send Priya the vendor list?"; b.minutes = 1
        b.refs = [.init(kind: "action", id: mine.id.uuidString, project: "Orion", was: mine.text, meeting: m.id)]
        b.tell = [.init(who: "Priya Shah", words: "Priya, here is the vendor list you asked for. Tell me if anything is missing.")]
        var c = Matter(id: "", project: "Orion", title: "Find someone for the rollback plan", line: "Ravi has it, and he\u{2019}s on the copy test all week.")
        c.check = "Is Kim taking the rollback plan?"; c.minutes = 5
        c.refs = [.init(kind: "action", id: his.id.uuidString, project: "Orion", was: his.text, meeting: m.id)]
        c.choices = [.init(label: "Kim Park", why: "Kim did the last one, and has room this week.", who: "Kim Park", best: true), .init(label: "Marcus Lee", why: "Marcus knows the system, and is busy with Vega.", who: "Marcus Lee")]
        var run = DayRun()
        run.madeAt = evening ? now.addingTimeInterval(-600) : now.addingTimeInterval(-13 * 3600)
        run.jiraAt = now.addingTimeInterval(-86_400)
        run.say = [.init(project: "Orion", text: "The first copy test failed, so the cutover moves. We\u{2019}re looking at \(word(d(18)))."), .init(project: "Vega", text: "The test date still stands. We need someone to get access.")]
        run.known = ["Marcus approves Vega\u{2019}s data. You were waiting for that."]
        run.plan = "Orion\u{2019}s cutover now falls in the next sprint."
        run.changed = ["Ravi said the copy test failed."]
        run.matters = [a, b, c].map { x in var y = x; y.id = Matter.id(x.refs); for i in y.choices.indices { y.choices[i].ref = y.refs[0] }; return y }
        if evening { store.changeWork { $0.stories = [Self.story(m.id, now)] } }
        // The order first, only in its own picture; the others are after the user said they're ready.
        UserDefaults.standard.set(screen == "p-matter-order" ? "" : TodayLog.day(now), forKey: "dayStarted")
        DayOrder.set([], TodayLog.day(now))
        run.opening = "Orion\u{2019}s date can\u{2019}t hold, so today is about telling people before they plan around it."
        run.matters[0].place = "Everyone plans around the old date"
        run.matters[1].place = "Priya is waiting, and it takes a minute"
        run.matters[2].place = "Ravi can\u{2019}t do both this week"
        run.matters[0].minutes = 90
        run.matters[1].then = "Then Priya can choose a vendor this week, and the order goes in before the cutover."
        run.matters[1].frees = [.init(what: "Priya can choose a vendor", under: "This week. She\u{2019}s waiting"), .init(what: "Ravi can order the new system", under: "Once it\u{2019}s chosen"), .init(what: "Orion can move over", under: word(d(18)))]
        run.matters[0].then = "Then everyone plans around the new date, and Vega\u{2019}s test stays where it is."
        store.changeWork { w in
            w.days = [run]
            guard moment == .between else { return }
            w.answers = [HeardAnswer(meetingID: m.id, meetingTitle: "Orion sync", question: "Did the second copy test pass?", project: "Orion", answered: true, answer: "Priya: the second copy test passed", quote: "it passed this morning"),
                         HeardAnswer(meetingID: m.id, meetingTitle: "Orion sync", question: "Who can undo the cutover?", project: "Orion", answered: false)]
        }
        seedGroups(store, m.id, his.id, cut.id)
        if screen.hasPrefix("p-matter-loop") { seedLoop(store, now, m.id, mine.id) }
    }

    /// Today as a loop (0.76): finished work on top, something just given, what came back, and the evening's question. All made up.
    @MainActor private static func seedLoop(_ store: MeetingStore, _ now: Date, _ meeting: UUID, _ mine: UUID) {
        var h = Handed(title: "Put in the change request: New boards in production", kind: .request, project: "Orion", words: "# New boards in production\n\nNobody can see whether the copy worked until the boards are in production.")
        h.at = now.addingTimeInterval(-3 * 3600)
        var k = Handed(title: "Send Kim the message about the spare laptops", kind: .message, who: "Kim Park", project: "Orion", words: "Kim, how many spare laptops do we have?")
        k.at = now.addingTimeInterval(-5 * 3600)
        var old = Handed(title: "Put the ticket in Jira: Copy step is slow", kind: .ticket, project: "Orion", words: "Summary: Copy step is slow")
        old.at = now.addingTimeInterval(-3 * 86_400)
        store.changeWork { w in
            w.days[0].matters.swapAt(0, 1)
            w.days[0].matters[0].outcome = "Priya can choose a vendor this week"
            w.handed = [old, k, h]
        }
        switch screen {
        case "p-matter-loop-ready", "p-matter-loop-given":
            var t = Started(kind: .ticket, title: "Vendor list for the new system", why: "Priya asked for it.")
            t.type = "Story"; t.jiraProject = "ORION"; t.actionID = mine; t.meetingID = meeting; t.project = "Orion"
            t.story = "As the person choosing, I can see every vendor in one place with price and support, so the choice is made this week."
            t.doneWhen = ["Every vendor has a price", "Support hours are listed", "Priya has read it"]
            store.changeWork { $0.started = [t] }
            if screen == "p-matter-loop-given" { store.finishStarted(t.id, "Emailed to you") }
        case "p-matter-loop-decide":
            store.changeWork { w in w.days[0].matters.swapAt(0, 1); w.days[0].matters[0].unknown = ""; w.days[0].matters[0].tell = [] }
        case "p-matter-loop-back-between":
            if var x = store.meeting(meeting) { x.startedAt = now.addingTimeInterval(-2400); x.endedAt = now.addingTimeInterval(-300); store.save(x) }
            store.changeWork { w in
                for i in w.handed.indices where w.handed[i].id != k.id { w.handed[i].state = "did"; w.handed[i].doneAt = now; w.handed[i].how = "Heard in Orion sync"; w.handed[i].heardIn = meeting; w.handed[i].quote = i == 0 ? "the slow copy ticket is in" : "I saw your change request this morning" }
                w.days[0].matters.swapAt(0, 1)
                w.days[0].matters[0].at = now; w.days[0].updatedAt = now; w.days[0].updatedAfter = "Orion sync"
            }
        default: break
        }
    }

    /// Orion's page in groups (0.75). All made up.
    @MainActor private static func seedGroups(_ store: MeetingStore, _ meeting: UUID, _ his: UUID, _ cut: UUID) {
        guard let p = store.project(named: "Orion") else { return }
        let first = "action:" + his.uuidString, then = "item:" + cut.uuidString, rest = store.groupThings(p).keys.filter { $0 != first && $0 != then }.sorted(), half = rest.count / 2
        let map = ProjectMap(id: p.id, lead: "Orion can\u{2019}t move over until a copy test passes, and the date can\u{2019}t hold.", groups: [
            .init(name: "Everyone on the new system", line: "Waits on a copy test that works. Ravi Shah has it. The date isn\u{2019}t confirmed.", waits: [first], then: [then], others: Array(rest.prefix(half))),
            .init(name: "A way back if it goes wrong", line: "Nobody has written the plan yet.", others: Array(rest.dropFirst(half))),
        ], meetings: [meeting])
        store.changeWork { $0.maps = [map] }
    }

    /// One thing stuck with things waiting on it, help nobody gave, and a project gone quiet (0.56). All made up.
    @MainActor private static func seedPush(_ store: MeetingStore, _ now: Date) {
        let day: TimeInterval = 86_400, short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        func item(_ kind: ProjectStatus.Kind, _ t: String, _ days: Double?, _ who: String?, _ said: String = "") -> ProjectStatus.Item {
            let from = store.keptMeetings.first { $0.title == "Orion sync" }
            return .init(id: UUID(), kind: kind, text: days.map { "\(t) \(now.addingTimeInterval($0 * day).formatted(short))" } ?? t, heardCount: 2, confirmed: true, closed: false,
                         sources: [.init(meetingID: from?.id ?? UUID(), meetingTitle: "Orion sync", date: now.addingTimeInterval(-3 * day), heard: said.isEmpty ? nil : said)], updatedAt: now.addingTimeInterval(-3 * day), roamOwner: who)
        }
        guard var o = store.project(named: "Orion") else { return }
        let access = item(.milestone, "Test access", -1, "Marcus Lee", "We can\u{2019}t start until we have access."), copy = item(.milestone, "Copy test", 2, "Ravi Shah")
        o.items.removeAll { $0.kind == .milestone && !$0.text.hasPrefix("Cutover") }
        o.items += [access, copy]
        let cut = o.items.first { $0.text.hasPrefix("Cutover") }?.id ?? UUID()
        let state: ProjectStatus.Need.State = screen == "p-push-ask" ? .suggested : .yes
        o.needs = [.init(from: WorkStep.ref(access.id), to: WorkStep.ref(copy.id), state: state, at: now), .init(from: WorkStep.ref(copy.id), to: WorkStep.ref(cut), state: state, at: now)]
        store.saveProject(o)
        if screen != "p-push-ask", var v = store.project(named: "Vega") { v.items.append(item(.ask, "Sign-off for the database", nil, nil)); store.saveProject(v) }
        store.saveProject(ProjectStatus(name: "Nova", updatedAt: now.addingTimeInterval(-12 * day)))
        for (n, ago) in [("Orion", 3.0), ("Lyra", 2), ("Vega", 4), ("Nova", 12)] {
            var m = Meeting.new(startedAt: now.addingTimeInterval(-ago * day)); m.title = "\(n) check-in"; m.endedAt = m.startedAt.addingTimeInterval(900); m.summary = "- \(n) moved along"
            m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: [n]); store.save(m)
        }
        store.saveRankingQuietly({ var r = store.ranking; r.projects = ["Orion", "Lyra", "Vega", "Nova"]; return r }())
        if screen == "p-push-sent", let m = store.pushing(now).matter, let s = m.tell.first { store.toldThem(m, s, words: s.words); UndoCenter.shared.hide() }
    }

    /// Decisions of every kind, one replaced and two that may not fit (0.55). All made up.
    @MainActor private static func seedDecisions(_ store: MeetingStore, _ now: Date) {
        func add(_ title: String, _ days: Double, _ who: [String], _ said: String, _ list: [(String, DecisionKind, String, String)]) -> Meeting {
            var m = Meeting.new(startedAt: now.addingTimeInterval(-days * 86_400)); m.title = title; m.endedAt = m.startedAt.addingTimeInterval(1500); m.attendees = who
            m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt.addingTimeInterval(1500), transcript: said, brief: nil, briefError: nil)]
            m.summary = "- " + said; m.record = MeetingRecord(decisions: list.map(\.0), openQuestions: [], risks: [], projects: ["Orion"])
            for d in list { m.note(d.0) { $0.kind = d.1; $0.who = d.2.isEmpty ? nil : d.2; $0.why = d.3.isEmpty ? nil : d.3 } }
            return m
        }
        let new = add("Orion sync", 8, ["Ravi Shah", "Priya Shah"], "The copy tool runs in test first, then live. The first run failed.", [("The copy tool runs in test first, then live", .built, "Ravi", "The first run failed"), ("One request covers all the test changes", .security, "Dana and Ravi", ""), ("Turn the old server off on January 16", .dates, "Marcus", ""), ("Slide 4 stays in the backup", .small, "", "")])
        var old = add("Orion planning", 27, ["Ravi Shah", "Marcus Lee"], "The copy tool goes straight to live, because we need it before the holidays.", [("The copy tool goes straight to live", .built, "Ravi", ""), ("Keep the old server until March", .dates, "Marcus", ""), ("The dashboard stays off the internet", .security, "Marcus", "Security asked for it"), ("Plan sprints at half of what we think we can do", .work, "Priya", ""), ("Kim runs the visitor sign-in", .owner, "Priya", "")])
        old.note("The copy tool goes straight to live") { $0.replacedBy = .init(meeting: new.id, key: MeetingLibrary.key("The copy tool runs in test first, then live")) }
        old.note("Keep the old server until March") { $0.ask = .init(meeting: new.id, key: MeetingLibrary.key("Turn the old server off on January 16")) }
        store.save(old); store.save(new)
    }

    // MARK: End of sprint (0.46)

    /// A sprint three projects just finished, with a report drafted for each. All made up.
    @MainActor private static func seedSprint(_ store: MeetingStore, _ now: Date) {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let ends = screen != "p-sprint-start"
        let begin = cal.date(byAdding: .day, value: ends ? -20 : 0, to: today) ?? today
        var list: [JiraItem] = []
        for (p, planned, done, added) in [("ORION", 12, 9, 2), ("VEGA", 11, 11, 0), ("LYRA", 8, 3, 0)] {
            for n in 1...(planned + added) {
                var i = JiraItem(key: "\(p)-\(100 + n)", summary: "Step \(n)", type: "Story", status: ends && (n <= done || n > planned) ? "Done" : "To Do")
                i.projectName = p.capitalized; i.sprint = "Sprint 4"; i.acceptance = "[ ] It works"
                list.append(i)
            }
        }
        store.importJira(list, source: "Sample")
        store.changeWork { b in var s = SprintSetup(); s.firstDay = begin; s.changedAt = now; b.sprintSetup = s }
        guard ends, let on = SprintCalendar.sprint(store.sprintSetup, on: now) else { return }
        let planned = list.filter { i in !(i.project == "ORION" && ["ORION-113", "ORION-114"].contains(i.key)) }.map { i -> SprintTicket in var t = SprintTicket(i); t.done = false; t.status = "To Do"; return t }
        store.changeWork { $0.sprints = [SprintList(name: "Sprint 4", names: ["Sprint 4"], start: on.start, end: on.end, planned: planned, now: begin)] }
        guard screen != "p-sprint-today" else { return }
        let id = SprintCalendar.id(on.start)
        func made(_ p: String, _ met: SprintReport.Met) -> SprintReport { var r = SprintReport(sprint: id, project: p); r.met = met; return r }
        var o = made("Orion", .mostly)
        o.goal = "People sign in the new way"; o.serves = "PI objective 2, one way to sign in"; o.metWhy = "Staff sign in the new way. Visitors wait for Sprint 5."
        func l(_ t: String, _ n: String) -> SprintReport.Line { .init(text: t, note: n) }
        o.sections = [.init(id: "new", title: "", lines: [l("Staff sign in with one password", "4 tickets"), l("Three wrong tries lock the account", "3 tickets"), l("Support can see why a sign-in failed", "2 tickets, and 2 added midway")]),
                      .init(id: "carried", title: "", lines: [l("Sign-in for visitors", "Waited 6 days for Cyber\u{2019}s answer"), l("Copy test, part 2", "Ravi was out for 3 days")]),
                      .init(id: "decided", title: "", lines: [l("Lock an account after three tries", "Decided in Orion sync"), l("The test data may not be ready", "A risk, Kim has it")]),
                      .init(id: "next", title: "", lines: [l("Finish sign-in for visitors", "Waits on Cyber"), l("Start the practice restore", "PI objective 3")])]
        o.questions = [.init(text: "Was staff sign-in accepted?", why: "Jira says Done. Nobody said it was accepted at the review.", answers: [.init(label: "Yes, accepted", line: "Staff sign-in was accepted at the review"), .init(label: "Not yet", line: "Staff sign-in still has to be accepted")])]
        SprintWriter.shared.put(o)
        SprintWriter.shared.put(made("Vega", .met))
        SprintWriter.shared.put(made("Lyra", .not))
    }

    // MARK: Jira, worked out (0.45)

    /// One ticket with everything an export can say, moved by the second import, and a change of the user's own.
    @MainActor private static func seedTicket(_ store: MeetingStore, _ now: Date) {
        let day: (Int) -> Date? = { Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: now)) }
        var e = JiraItem(key: "ORION-12", summary: "One sign-in", type: "Epic", status: "In Progress"); e.components = ["Operations"]
        var t = JiraItem(key: "ORION-31", summary: "Approve access to the test database", type: "Story", status: "In Progress")
        t.assignee = "Ravi Shah"; t.components = ["Operations"]; t.labels = ["access"]; t.sprint = "Sprint 4"; t.pi = "PI 2"; t.priority = "High"; t.points = "3"
        t.parentLinkRaw = "ORION-12"; t.epicLinkRaw = "ORION-12"; t.parent = "ORION-12"; t.created = day(-20); t.targetStart = day(-6); t.targetEnd = day(2)
        t.description = "The copy test needs its own database, and the people running it need to sign in to it."; t.acceptance = "[ ] Testers can sign in\n[ ] Access ends with the test"
        t.links = [JiraLink(relation: "blocks", key: "ORION-12")]
        store.importJira([e, t], source: "Sample")
        t.targetEnd = day(7)
        store.importJira([e, t], source: "Sample")
        try? store.jiraUpdate("ORION-31", ["Priority": "Highest"], why: "Sample")
        store.markJiraSent(now.addingTimeInterval(-3 * 86_400))
        try? store.jiraUpdate("ORION-31", ["Sprint": "Sprint 5"], why: "Sample")
        var f = JiraFix(id: "fix-status-ORION-31", kind: "status", keys: ["ORION-31"], title: "Ravi said this is waiting, and Jira says it\u{2019}s moving")
        f.options = [.init(label: "Change the status", edits: [.init(act: "set", key: "ORION-31", field: "Status", to: "Blocked")], best: true)]
        store.keepFixes([f])
    }

    /// The drawing's own answers, all made up.
    @MainActor private static func seedFixes(_ store: MeetingStore, _ now: Date) {
        func item(_ key: String, _ type: String, _ summary: String, _ team: String = "Operations", parent: String? = nil) -> JiraItem {
            var i = JiraItem(key: key, summary: summary, type: type, status: "To Do"); i.components = [team]; i.parent = parent; return i
        }
        var link = item("ORION-12", "Epic", "One sign-in"); link.links = [JiraLink(relation: "is blocked by", key: "ORION-31"), JiraLink(relation: "relates to", key: "VEGA-40")]
        store.importJira([item("ORION-2", "Initiative", "Keep the service running"), link, item("ORION-31", "Story", "Fix the sign-in rule", parent: "ORION-12"), item("VEGA-40", "Story", "Turn on the new firewall rule"),
                          item("CYB-1", "Epic", "Checks and approvals", "Cyber"), item("ORION-44", "Epic", "Watch the database"), item("ORION-51", "Epic", "Practice a restore"), item("ORION-60", "Epic", "Sign-in for staff"),
                          item("VEGA-18", "Epic", "One password for all apps"), item("LYRA-9", "Epic", "Sign-in for visitors")], source: "Sample")
        store.keepFixes(allFixes(store, now))
    }

    @MainActor static func fixGap(_ store: MeetingStore) -> [JiraGap]? {
        let k = screen.replacingOccurrences(of: "p-jirafix-", with: "")
        return store.jira.fixes.filter { $0.kind.hasPrefix(k) && $0.state == "ready" }.compactMap { f in f.known.map { JiraGap(kind: $0, keys: f.keys, title: f.title, detail: f.detail, weight: 90) } }
    }

    @MainActor private static func allFixes(_ store: MeetingStore, _ now: Date) -> [JiraFix] {
        func d(_ n: Int) -> String { JiraBook.dayText(BackPlan.workday(now, n, .current)) }
        func set(_ k: String, _ f: String, _ to: String, _ why: String = "") -> JiraFix.Edit { .init(act: "set", key: k, field: f, to: to, why: why) }
        func fix(_ k: JiraGap.Kind, _ keys: [String], _ title: String, _ detail: String) -> JiraFix {
            var f = JiraFix(id: JiraGap(kind: k, keys: keys, title: title, detail: "", weight: 0).id, kind: k.rawValue, keys: keys, title: title)
            f.detail = detail; f.basis = JiraFix.basis(keys, store.jira); return f
        }
        var a = fix(.criteria, ["ORION-31"], "Fix the sign-in rule", "It has no acceptance criteria.")
        a.options = [.init(label: "What done looks like", edits: [set("ORION-31", "Acceptance Criteria", "[ ] Users with an expired password are asked to set a new one\n[ ] Three wrong tries lock the account for a set time\n[ ] Support can see why a sign-in failed")], best: true)]
        a.questions = [.init(text: "How long should an account stay locked?", who: "Ravi Shah", why: "Nobody gave a number"), .init(text: "Does this cover the mobile app too?", who: "Priya Shah", why: "Said once, never settled")]
        a.evidence = ["Orion sync, Dec 17: \u{201C}lock it after three tries\u{201D}", "ORION-12, the epic it belongs to"]
        var b = fix(.dates, ["ORION-31"], "Fix the sign-in rule", "It has no dates.")
        b.options = [.init(label: "After the copy test", why: "Ravi is free then, and it ends with the sprint.", cost: "Nothing else moves", edits: [set("ORION-31", JiraBook.targetStart, d(7)), set("ORION-31", JiraBook.targetEnd, d(11))], best: true),
                     .init(label: "Now, with Kim", why: "Done sooner, with more to spare.", cost: "Kim stops the backups, and Vega moves a week", edits: [set("ORION-31", JiraBook.targetStart, d(1)), set("ORION-31", JiraBook.targetEnd, d(5))]),
                     .init(label: "After the cutover", why: "Nobody is rushed.", cost: "The cutover goes ahead without it. Marcus has to agree", edits: [set("ORION-31", JiraBook.targetStart, d(16)), set("ORION-31", JiraBook.targetEnd, d(20))])]
        b.questions = [.init(text: "Is a week still right?", who: "Ravi Shah", why: "He said it before the scope grew")]
        b.evidence = ["The cutover waits on this", "Ravi said it takes about a week, Dec 22", "Ravi has the copy test first"]
        var c = fix(.otherTeam, ["VEGA-40"], "Turn on the new firewall rule", "Part of this is Cyber\u{2019}s work, and Cyber has no ticket for it.")
        var t = JiraFix.Edit(act: "create", key: "T1"); t.project = "CYB"; t.type = "Story"; t.component = "Cyber"; t.parent = "CYB-1"; t.summary = "Review the new firewall rule"
        t.description = "Cyber checks the rule before Operations turns it on."; t.criteria = ["Cyber says yes, or says what to change", "The answer is on both tickets"]
        c.options = [.init(label: "Add a ticket for Cyber", why: "Operations can\u{2019}t turn the rule on until Cyber says yes.", edits: [t, .init(act: "link", key: "VEGA-40", field: "is blocked by", to: "T1")], best: true),
                     .init(label: "Move the whole ticket to Cyber", why: "Only if Cyber turns it on too.", cost: "Operations loses sight of it", edits: [set("VEGA-40", "Component/s", "Cyber")])]
        c.evidence = ["The ticket says \u{201C}security approval needed\u{201D}", "Dana said Dec 22 that Cyber has to look first", "Nothing in the Cyber backlog covers it"]
        var e = fix(.initiatives, ["ORION-44", "ORION-51", "ORION-60", "VEGA-18", "LYRA-9"], "5 epics have no initiative", "2 fit one you have. 3 belong together, and nothing covers them.")
        e.pickOne = false
        var n = JiraFix.Edit(act: "create", key: "T1"); n.project = "ORION"; n.type = "Initiative"; n.component = "Operations"; n.summary = "Give every site one way to sign in"
        e.options = [.init(label: "Keep the service running", why: "ORION-2 already holds backups, alerts, on-call and recovery.", edits: [set("ORION-44", "Parent Link", "ORION-2", "Waits on the alerts epic"), set("ORION-51", "Parent Link", "ORION-2", "Finishes what recovery starts")]),
                     .init(label: "Give every site one way to sign in", why: "All 3 change how people sign in, and Dana called it one effort.", edits: [n, set("ORION-60", "Parent Link", "T1", "Same team and date"), set("VEGA-18", "Parent Link", "T1", "Waits on ORION-60"), set("LYRA-9", "Parent Link", "T1", "Says \u{201C}same sign-in as Orion\u{201D}")])]
        e.questions = [.init(text: "Does LYRA-9 stay on its own?", who: "Priya Shah", why: "Its goal is visitors, not staff")]
        var s = fix(.status, ["ORION-31"], "Jira says To Do, and Ravi said it\u{2019}s finished", "")
        s.meeting = "Orion sync"
        s.options = [.init(label: "Mark it done", why: "Ravi said so in Orion sync.", edits: [set("ORION-31", "Status", "Done")], best: true)]
        s.evidence = ["Orion sync, Dec 28: \u{201C}the sign-in rule is live\u{201D}"]
        func one(_ k: JiraGap.Kind, _ keys: [String], _ title: String, _ detail: String, _ label: String, _ why: String, _ edits: [JiraFix.Edit], _ said: [String]) -> JiraFix {
            var f = fix(k, keys, title, detail); f.options = [.init(label: label, why: why, edits: edits, best: true)]; f.evidence = said; return f
        }
        var half = JiraFix.Edit(act: "create", key: "T1"); half.project = "ORION"; half.type = "Story"; half.component = "Operations"; half.parent = "ORION-12"; half.summary = "Lock an account after three wrong tries"
        half.criteria = ["Three wrong tries lock the account", "Support can unlock it"]
        var plan = half; plan.summary = "Find a second site before March"; plan.criteria = ["Two sites are priced", "Dana picks one"]
        let more: [JiraFix] = [
            one(.decision, ["ORION-31"], "The meeting decided something the ticket doesn\u{2019}t say", "Ravi and Dana agreed to lock after five tries, not three.", "Say five tries", "The ticket still says three.", [set("ORION-31", "Acceptance Criteria", "[ ] Five wrong tries lock the account")], ["Orion sync, Dec 28: \u{201C}let\u{2019}s make it five\u{201D}"]),
            one(.blocker, ["ORION-31", "VEGA-40"], "One of these waits on the other, and Jira doesn\u{2019}t say so", "The sign-in rule can\u{2019}t go live until the firewall rule is on.", "Link the two", "Then both teams see the wait.", [.init(act: "link", key: "ORION-31", field: "is blocked by", to: "VEGA-40")], ["Vega sync, Dec 23: \u{201C}sign-in has to wait for us\u{201D}"]),
            one(.sprint, ["ORION-31", "VEGA-40"], "ORION-31 is due before what it waits on", "VEGA-40 ends a week later.", "Move the sign-in rule a week", "Nothing else waits on it.", [set("ORION-31", JiraBook.targetStart, d(10)), set("ORION-31", JiraBook.targetEnd, d(14))], ["VEGA-40 has one person on it"]),
            one(.twice, ["ORION-60", "LYRA-9"], "Is this the same work twice?", "ORION-60: Sign-in for staff\nLYRA-9: Sign-in for visitors", "Link them, and keep both", "They share the design, and the people signing in differ.", [.init(act: "link", key: "LYRA-9", field: "relates to", to: "ORION-60")], ["Both say \u{201C}same sign-in page\u{201D}"]),
            one(.split, ["ORION-31"], "Fix the sign-in rule", "It looks too big for one sprint.", "Split the account lock out", "It can ship by itself.", [half], ["11 acceptance criteria, in two groups"]),
            one(.priority, ["VEGA-40", "ORION-31"], "Turn on the new firewall rule", "It\u{2019}s marked Low, and ORION-31 waits on it.", "Raise it to High", "Your first project can\u{2019}t move without it.", [set("VEGA-40", "Priority", "High")], ["Orion is first in your order"]),
            one(.finished, ["CYB-1"], "Checks and approvals", "All 4 of its stories are done, and it\u{2019}s still open.", "Close it", "Nothing is left in it.", [set("CYB-1", "Status", "Done")], ["The last story closed Dec 19"]),
            one(.risk, [], "The site may close in March", "A serious risk on Orion, with no ticket for it.", "Add a ticket for a second site", "Nobody is working on this yet.", [plan], ["Said in 2 meetings, last on Dec 22"]),
        ]
        let k = screen.replacingOccurrences(of: "p-jirafix-", with: "")
        return ([a, b, c, e, s] + more).filter { $0.kind.hasPrefix(k) || screen == "p-jirafix-today" && $0.kind == "status" }
    }

    // MARK: For a whole team (0.44)

    static let planningID = UUID()
    /// A planning meeting for one team, across every project. All made up.
    @MainActor private static func seedPlanning(_ store: MeetingStore, _ now: Date) {
        func due(_ days: Double) -> String { now.addingTimeInterval(days * 86_400).formatted(.dateTime.month(.abbreviated).day()) }
        var m = Meeting.new(startedAt: now.addingTimeInterval(-3600))
        m.id = planningID
        m.title = "Database sprint planning"
        m.endedAt = now.addingTimeInterval(-600)
        m.summary = "- The next 3 weeks were planned for every project"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion", "Lyra", "Vega"])
        m.actions = [ActionItem(id: UUID(), text: "Send the sprint goal", done: false, due: due(1), mine: true, area: "Database"),
                     ActionItem(id: UUID(), text: "Check who is out in the next 3 weeks", done: false, owner: "Kim Park", due: due(4), area: "Database"),
                     ActionItem(id: UUID(), text: "Finish the Orion login test plan", done: false, owner: "Ravi Shah", due: due(9), area: "Database"),
                     ActionItem(id: UUID(), text: "Move the Vega backups", done: false, owner: "Kim Park", due: due(12), area: "Database")]
        store.save(m)
        guard screen == "p-team" else { return }
        store.setWholeTeam(m.id, "Database")
        if var p = store.project(named: "Database") {
            p.items.append(.init(id: UUID(), kind: .risk, text: "Two people out in the same week", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roam: "owned", roamOwner: "Kim Park"))
            p.gaps = ["Do we keep the 3-week sprint?"]
            store.saveProject(p)
        }
    }

    // MARK: Started for you (0.38)

    /// The drawings' own words, all made up.
    @MainActor private static func seedStarted(_ store: MeetingStore, _ now: Date) {
        let m = store.meetings.first { $0.title == "Orion sync" }
        func item(_ key: String, _ type: String, _ summary: String, parent: String? = nil) -> JiraItem {
            var i = JiraItem(key: key, summary: summary, type: type, status: "To Do")
            i.components = ["Observability"]
            i.parent = parent
            return i
        }
        store.importJira([item("ORION-12", "Epic", "Watch the mobile app"), item("ORION-31", "Story", "Plan how the old database is put back", parent: "ORION-12")], source: "Sample")
        var t = Started(kind: .ticket, title: "Observability plan for the mobile app", why: "Dana asked for it on the call.")
        t.type = "Story"; t.parent = "ORION-12"; t.jiraProject = "ORION"; t.component = "Observability"
        t.story = "As a support lead, I can see when the mobile app is slow or failing, so I hear about it before users call."
        t.doneWhen = ["What to watch is agreed with support", "Alerts reach the on-call person", "The plan is reviewed by Security"]
        var a = Started(kind: .message, title: "Ask Ravi for the rollback plan", why: "The cutover can\u{2019}t be approved without it.")
        a.draft = MailDraft(kind: .email, to: ["Ravi Shah"], subject: "Rollback plan", body: "Ravi, can you send me the rollback plan by Friday? The cutover can\u{2019}t be approved without it.")
        var b = Started(kind: .meeting, title: "Fix or replace the copy test", why: "It failed twice, and the cutover waits on it.")
        var d = MailDraft(kind: .meeting, to: ["Ravi Shah", "Marcus Lee"], subject: b.title)
        d.length = "30 minutes"; d.purpose = "Choose: fix the copy test, or replace it"; d.agenda = ["What failed, Ravi, 5 min", "Fix or replace, 20 min", "Who tells training, 5 min"]
        b.draft = d
        var all = [t, a, b]
        for i in all.indices { all[i].meetingID = m?.id; all[i].madeAt = now.addingTimeInterval(Double(-i)) }
        if screen == "p-tojira" {
            for m in store.keptMeetings { for x in m.actions ?? [] { var c = t; c.id = UUID(); c.meetingID = m.id; c.actionID = x.id; all.append(c) } }
        }
        store.changeWork { $0.started = screen == "p-close" ? [a, b] : all }
        if screen == "p-planned" {
            func at(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: now) ?? now }
            Planner.shared.pretend(BackPlan(goal: "L1", goalDate: at(20), steps: [
                .init(id: "L2", title: "Training is done", days: 5, from: .said, why: "Dana said 1 week", waitsOn: ["L1"], owner: "Dana Reyes"),
                .init(id: "L1", title: "Cutover", days: 1, from: .you, why: "Your date", waitsOn: ["L3"]),
                .init(id: "L3", title: "Rollback plan approved", days: 3, from: .guess, why: "My guess", waitsOn: ["L4"]),
                .init(id: "L4", title: "Copy test passes", days: 5, from: .said, why: "The last one took 5 days", waitsOn: ["S1"]),
                .init(id: "S1", title: "Order the test database", days: 10, from: .said, why: "Ravi said 2 weeks", waitsOn: [], owner: "Ravi Shah")],
                questions: [.init(step: "L3", text: "How long does the approval take?", choices: ["3 days", "1 week", "2 weeks"], ask: "Marcus Lee")]), "Orion")
            return
        }
        if ["p-reports", "p-recipe", "p-filed", "p-day-reports"].contains(screen) {
            var kept = Array(ReportStarters.all.prefix(5))
            kept[1].title = "Weekly for Dana"; kept[1].who = "Dana Reyes"; kept[1].never = ["Dates that aren\u{2019}t confirmed"]
            for i in kept.indices { kept[i].changedAt = now }
            var weekly = FiledReport(recipe: kept[1].id, title: "Weekly for Dana", text: "Weekly for Dana\n\nMoved\n- Orion\u{2019}s test database is open.\n- Vega has a short list of what it needs.\n\nStuck\n- Nobody can plan Orion\u{2019}s cutover until a copy test passes.\n\nFrom you\n- Who leads the security review, so it has an owner.", at: now.addingTimeInterval(-3600))
            weekly.seenAt = now
            var a = Advice(headline: "Ravi has too much this sprint. Move one thing to Priya.", line: "Three things wait on Ravi this week, and two of them wait on the same day.")
            a.options = [.init(title: "Give Priya the access request", why: "Priya has room, and Vega\u{2019}s date holds.", who: "Priya Patel", words: "Priya, can you take the access request for Vega? Ravi has three things due this week, and it would keep Vega on its date.", best: true),
                         .init(title: "Move Vega back a week", why: "Ravi keeps both, and Vega starts later.")]
            a.rests = [.init(title: "Ravi Shah", detail: "7 open items, 3 due this week", warn: true), .init(title: "Priya Patel", detail: "2 open items, none due this week")]
            a.unknown = "I don\u{2019}t know who\u{2019}s on leave, or how big 3 of Ravi\u{2019}s items are."
            var old = FiledReport(recipe: kept[0].id, title: "Morning brief", text: "Morning brief\n\nSince yesterday\n- The copy test failed.", at: now.addingTimeInterval(-86_400))
            old.seenAt = now
            store.changeWork { $0.started = []; $0.reports = kept; $0.filed = [old, weekly, FiledReport(recipe: kept[4].id, title: "Who has too much", text: a.text, advice: a, at: now.addingTimeInterval(-600))] }
            return
        }
        if screen.hasPrefix("p-report") {
            var due = KeptReport(title: "Orion, every 2 weeks", ask: "Orion, the last 2 weeks", everyWeeks: 2, now: now)
            due.nextAt = now.addingTimeInterval(11 * 86_400)
            store.changeWork { $0.started = []; $0.reports = [due, KeptReport(title: "Ravi and Priya, last 3 days", ask: "Ravi and Priya, the last 3 days", everyWeeks: nil, now: now)] }
            guard screen == "p-reported" else { return }
            var plan = ReportPlan(title: "Orion, last 3 days", from: Calendar.current.startOfDay(for: now.addingTimeInterval(-2 * 86_400)), to: Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)))
            plan.ahead = now.addingTimeInterval(31 * 86_400); plan.projects = ["Orion"]; plan.people = ["Ravi Shah", "Priya Patel"]
            ReportWriter.shared.out = WrittenReport(plan: plan, sections: [
                .init(head: "Work done", lines: [.init(text: "Test database opened", note: "Ravi Shah"), .init(text: "Vendor list sent", note: "Priya Patel")]),
                .init(head: "Blockers", lines: [.init(text: "The copy test failed twice", note: "Ravi Shah has it"), .init(text: "Security review has no owner", note: "")]),
                .init(head: "Milestones, next month", lines: [.init(text: "Cutover", note: "moved a week"), .init(text: "Training starts", note: "")])], quiet: ["I heard nothing about Priya Patel on Orion in those days."])
            return
        }
        if screen == "p-closing" { Closer.shared.pretendWorking("31 actions, 12 questions and 9 risks, set against 18 meetings from the last 45 days."); return }
        guard screen == "p-close" else { return }
        var o = CloseOut()
        let any = CloseOut.Ref.question("none")
        o.done = [.init(ref: any, text: "Send the vendor list", why: "Orion sync, Dec 22: \u{201C}Priya has the list now\u{201D}"), .init(ref: any, text: "Open the test database", why: "Orion sync, Dec 23: \u{201C}It\u{2019}s up, use it\u{201D}"),
                  .init(ref: any, text: "Is two hours of downtime fine?", why: "Orion sync, Dec 23: decided, yes")]
        o.old = [.init(ref: .risk(project: "Orion", id: UUID()), text: "No backup before the holiday", why: "The holiday has passed"), .init(ref: any, text: "Book the Dec 18 room", why: "That day is over")]
        o.same = [.init(ref: any, text: "Write the rollback plan", why: "Also \u{201C}Draft rollback steps\u{201D}")]
        o.stuck = [a.id, b.id]
        o.counts = (31, 12, 9)
        Closer.shared.pretend(o)
    }

    // MARK: Explain my work (0.32)

    static var explains: Bool { screen.hasPrefix("p-explain") || screen.hasPrefix("p-my") }
    /// "p-part-Risks": a project open on one of its parts (0.77).
    static var projectPart: String { screen.hasPrefix("p-part-") ? String(screen.dropFirst(7)) : "Work" }
    static var workPart: String? {
        switch screen {
        case "p-myteams": return "Teams"
        case "p-myprojects": return "Projects"
        case "p-explain", "p-explain-ask", "p-mywork": return "Organization"
        default: return nil
        }
    }

    /// The drawing's own people: Lena at the top, three teams, Sam not placed, nobody leading Vega.
    @MainActor private static func seedExplain(_ store: MeetingStore) {
        UserDefaults.standard.removeObject(forKey: MeetingStore.workAsideKey)
        UserDefaults.standard.set(false, forKey: MeetingStore.workDoneKey)
        store.changePeople("", store.people + [Person(name: "Lena Ortiz", role: "Program lead")])
        for (p, a, j) in [("Kim Park", "Database", "Lyra"), ("Kim Park", "Database", "Vega"), ("Owen Clark", "Security", "Lyra"), ("Priya Shah", "Testing", "Lyra")] { store.setCover(p, area: a, project: j, true) }
        func item(_ project: String, _ start: String, _ area: String, _ who: String) {
            store.editProject(project, label: "") { p in if let i = p.items.firstIndex(where: { $0.text.hasPrefix(start) }) { p.items[i].area = area; p.items[i].roamOwner = who } }
        }
        item("Orion", "Rerun", "Database", "Ravi Shah"); item("Orion", "Cutover", "Security", "Marcus Lee"); item("Orion", "Train", "Testing", "Priya Shah")
        item("Lyra", "Demo", "Testing", "Priya Shah"); item("Vega", "Pilot", "Testing", "Sam Ortiz")
        store.editProject("Lyra", label: "") { $0.lead = "Priya Shah" }
        store.editProject("Orion", label: "") { $0.lead = "Ravi Shah" }
        if let o = store.project(named: "Orion"), let a = o.items.first(where: { $0.text.hasPrefix("Rerun") }), let b = o.items.first(where: { $0.text.hasPrefix("Cutover") }) {
            store.answerWaits([(from: WorkStep.ref(a.id), to: WorkStep.ref(b.id))], true, in: "Orion")
        }
        store.apply([.worksFor("Marcus Lee", "Lena Ortiz"), .worksFor("Priya Shah", "Lena Ortiz"), .worksFor("Kim Park", "Ravi Shah"), .worksFor("Owen Clark", "Marcus Lee")], to: store.myWork())
        store.changeMaps { b in
            guard let i = b.maps.firstIndex(where: { $0.kind == .organization }) else { return }
            if let l = b.maps[i].boxes.firstIndex(where: { $0.title == "Lena Ortiz" }) { b.maps[i].boxes[l].detail = "Program lead" }
            let sam = WorkMap.Box(id: "sam", title: "Sam Ortiz", detail: "Testing?", area: "Testing", sure: false)
            b.maps[i].boxes.append(sam)
            if let p = b.maps[i].boxes.first(where: { $0.title == "Priya Shah" }) { b.maps[i].link(p.id, "sam", sure: false) }
        }
        for t in ["Bringing on a customer", "Moving a release"] { _ = store.startMap(.process, title: t) }
        // The picture's question is the one after Sam's.
        if screen != "p-explain" { store.workAside = ["team:sam ortiz", "link:sam ortiz>priya shah"] }
        ExplainTalk.shared.pretend("Ravi leads Database, and he\u{2019}s on Orion.", [.worksFor("Ravi Shah", "Lena Ortiz"), .team("Ravi Shah", "Database", leads: true), .on("Ravi Shah", "Orion")], store)
        #if targetEnvironment(simulator)
        // The files it shares, beside the pictures, so they can be opened and looked at.
        if screen == "p-mywork" {
            let w = store.myWork(), all: [WorkDrawing] = [.organization(w), .teams(w), .projects(w)]
            let dir = URL(fileURLWithPath: "/tmp/shots")
            try? SlideFile.data(all, footer: "Sample")?.write(to: dir.appendingPathComponent("My work.pptx"))
            try? WorkExport.pdf(all).write(to: dir.appendingPathComponent("My work.pdf"))
            try? all.map(\.mermaid).joined(separator: "\n").write(to: dir.appendingPathComponent("My work.txt"), atomically: true, encoding: .utf8)
        }
        #endif
    }

    /// The list the picture shows in Work, and what Ravi has.
    private static func pictureWork(_ project: String, _ now: Date) -> [ActionItem]? {
        let cal = Calendar.current, short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        let today = now.formatted(short)
        let thursday = (cal.nextDate(after: now, matching: DateComponents(hour: 12, weekday: 5), matchingPolicy: .nextTime) ?? now).formatted(short)
        func a(_ text: String, _ owner: String?, _ due: String?, mine: Bool? = nil) -> ActionItem { ActionItem(id: UUID(), text: text, done: false, owner: owner, due: due, mine: mine) }
        if ["p-person", "p-people", "p-front", "p-between", "p-everyone", "p-goesby", "p-projects", "p-ranked", "p-ordering"].contains(screen) {
            return project == "Orion" ? [a("Rerun the copy test", "Ravi Shah", nil), a("Write the rollback plan", "Ravi Shah", thursday)] : project == "Lyra" ? [a("Run the load test", "Ravi Shah", thursday)] : nil
        }
        return project != "Orion" ? nil : [a("Send Priya the vendor list", nil, today, mine: true), a("Book the training room", nil, thursday, mine: true), a("Write the rollback plan", "Ravi Shah", thursday),
                                            a("Ask legal for a date", "Dana Reyes", nil), a("Check the login rule", nil, nil)]
    }

    @MainActor private static var settledID: UUID?
    @MainActor static func settling(_ store: MeetingStore) -> Settle.Source { settledID.map { .meeting($0) } ?? .all }
    static func giveEmail(_ now: Date) -> String {
        "Hi all,\n\nThe vendor can\u{2019}t staff that day, so the cutover moves one week.\n\nCan you send the site leads a new notice? Kim will rerun the copy test once the new date is set.\n\nNote the old license ends at the end of the month.\n\nRavi"
    }
    /// Three files from Teams (0.52): one with its day, one whose day was said, one that has neither.
    @MainActor static var teamsFiles: [TeamsFile] {
        func l(_ s: Double, _ who: String, _ t: String) -> TranscriptFile.Line { .init(start: s, end: s + 40, who: who, text: t) }
        let now = Date(), was = Calendar.current.date(bySettingHour: 11, minute: 3, second: 0, of: now.addingTimeInterval(-86_400)) ?? now
        return [TeamsFile(id: "t1", title: "Orion scrum", start: was, when: .said, lines: [l(7, "Kim Park", "The copy test passed on the second run."), l(79, "Luis Vega", "Thanks, Kim. Dana, do you want to go next?"),
                                                                                           l(88, "Dana Reyes", "Still waiting on read access. I\u{2019}ll ask Ravi today."), l(130, "Ravi Shah", "You\u{2019}ll have it by noon."), l(1035, "Kim Park", "Thanks.")],
                          photos: ["Kim Park": face(0.55), "Dana Reyes": face(0.08), "Ravi Shah": face(0.3)]),
                TeamsFile(id: "t2", title: "Orion standup", start: now, when: .heard("tomorrow, " + now.addingTimeInterval(86_400).formatted(.dateTime.month(.wide).day())),
                          lines: [l(4, "Dana Reyes", "Alright."), l(19, "Robert", "I got the first version running yesterday, with sample questions."), l(1300, "Dana Reyes", "See you tomorrow.")]),
                TeamsFile(id: "t3", title: "Vega draft review", start: nil, when: .unknown, lines: [l(5, "Dana Reyes", "Let me pull up the draft."), l(1100, "Robert", "Looks good.")])]
    }
    /// Files where the recorder didn't know the names (0.60).
    @MainActor static var voiceFiles: [TeamsFile] {
        func l(_ s: Double, _ who: String, _ t: String) -> TranscriptFile.Line { .init(start: s, end: s + 40, who: who, text: t) }
        let was = Calendar.current.date(byAdding: .day, value: -3, to: Date()) ?? Date()
        return [TeamsFile(id: "v1", title: "Orion sync", start: was, when: .said, lines: orionWords.enumerated().map { i, x in l(Double(i) * 45, x.0.replacingOccurrences(of: "Voice", with: "Speaker"), x.1) }),
                TeamsFile(id: "v2", title: "Lyra review", start: was.addingTimeInterval(7200), when: .said, lines: [l(5, "Dana Reyes", "The poster is ready to print."), l(60, "Ravi Shah", "Good. Send it over today.")])]
    }
    private static let orionWords = [("Marcus Lee", "Priya, where are we on access?"), ("Voice 1", "I sent the access request on Monday."), ("Marcus Lee", "Okay. I\u{2019}ll look for it today."), ("Voice 2", "Friday works for training, if the room is free.")]

    /// Earlier meetings of the same series, and some with voices nobody has named (0.60).
    @MainActor private static func seedVoices(_ store: MeetingStore, _ now: Date) {
        func save(_ title: String, _ ago: Double, _ words: [(String, String)], _ action: String? = nil) {
            let r = words.enumerated().map { i, x in TranscriptFile.Line(start: Double(i) * 45, end: Double(i) * 45 + 40, who: x.0, text: x.1) }
            var m = TranscriptFile.meeting(r, title: title, startedAt: now.addingTimeInterval(-ago * 86_400), me: "")
            m.cameFrom = "Teams"; m.summary = "- \(title)"
            if let action { m.actions = [ActionItem(id: UUID(), text: action, done: false, owner: "Priya Shah")] }
            store.save(m)
        }
        save("Orion sync", 8, [("Marcus Lee", "We need access before the copy test."), ("Priya Shah", "I will ask for it."), ("Kim Park", "Training can wait a week.")], "Send the access request")
        save("Orion sync", 15, [("Marcus Lee", "Let\u{2019}s start with the copy test."), ("Kim Park", "Training is on track.")])
        save("Orion sync", 22, [("Priya Shah", "The test database is slow."), ("Kim Park", "Two people still need training.")])
        guard screen == "p-unnamed" else { return }
        save("Orion sync", 4, orionWords)
        save("Lyra review", 12, [("Ravi Shah", "Dana, how does the poster look?"), ("Voice 1", "It is ready to print today."), ("Ravi Shah", "Thanks, Dana. Send it over.")])
        save("Vega planning", 26, [("Voice 1", "The photos have to move first."), ("Voice 2", "The laptops are counted already."), ("Voice 3", "The visitor list is still short.")])
    }

    /// A made-up face, drawn.
    @MainActor private static func face(_ hue: Double) -> Data {
        let r = ImageRenderer(content: ZStack {
            Color(hue: hue, saturation: 0.18, brightness: 0.86)
            Circle().fill(Color(hue: 0.07, saturation: 0.45, brightness: 0.55 + hue / 2)).frame(width: 96, height: 112).offset(y: -14)
            Capsule().fill(Color(hue: hue, saturation: 0.5, brightness: 0.35)).frame(width: 190, height: 120).offset(y: 106)
            Capsule().fill(Color(hue: 0.06, saturation: 0.6, brightness: 0.22)).frame(width: 100, height: 44).offset(y: -62)
        }.frame(width: 240, height: 240))
        #if os(iOS)
        return r.uiImage?.pngData() ?? Data()
        #else
        return r.nsImage?.tiffRepresentation ?? Data()
        #endif
    }
    @MainActor private static func teamsPeople(_ store: MeetingStore) {
        for (n, d) in teamsFiles[0].photos { PersonPhotos.shared.set(d, for: n) }
        guard let r = teamsFiles[0].recording(names: [:]) else { return }
        var m = TranscriptFile.meeting(r.speech.map { .init(start: $0.s, end: $0.e, who: $0.w, text: $0.t) }, title: r.title, startedAt: r.start, me: "")
        m.cameFrom = "Teams"
        m.summary = "- The copy test passed\n- Dana waits for read access"
        m.actions = [ActionItem(id: UUID(), text: "Give Dana read access", done: false, owner: "Ravi Shah"), ActionItem(id: UUID(), text: "Rerun the copy test", done: false, owner: "Kim Park")]
        m.record = MeetingRecord(decisions: ["Cutover stays Jan 26"], openQuestions: [], risks: [], projects: ["Orion"])
        store.save(m)
        settledID = m.id
    }

    @MainActor static var givenID: UUID? { settledID }
    /// The user moves the cutover a week, so the yellow bar offers to tell Ravi.
    @MainActor static func moveCutover(_ store: MeetingStore) {
        guard let i = store.project(named: "Orion")?.items.first(where: { $0.text.hasPrefix("Cutover") }) else { return }
        store.setMilestoneDate(i.id, Date().addingTimeInterval(20 * 86_400), in: "Orion")
    }

    /// What a meeting an hour ago changed, for "after the meeting"; and the picture's risks.
    @MainActor private static func pictureChanges(_ store: MeetingStore, _ now: Date) {
        let day: TimeInterval = 86_400, short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        guard var p = store.project(named: "Orion") else { return }
        if screen == "p-run" {
            // Three late and two ahead, under a page marked on track (0.47).
            p.level = .onTrack
            p.items.removeAll { $0.kind == .milestone }
            func add(_ t: String, _ days: Double?, _ who: String?) {
                let text = days.map { t + "; " + now.addingTimeInterval($0 * day).formatted(short) } ?? t
                p.items.append(.init(id: UUID(), kind: .milestone, text: text, heardCount: 1, confirmed: true, closed: false, sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: now.addingTimeInterval(-20 * day), heard: nil)], updatedAt: now, roamOwner: who))
            }
            add("Review the access request", -9, nil); add("Ravi updates the sign-in diagram", -12, nil); add("Confirm the storage plan", -12, nil)
            add("Pilot opens", 25, "Dana Reyes"); add("Agree where traces are kept", nil, nil)
            store.saveProject(p)
            return
        }
        if screen == "p-teams-meeting" || screen == "p-teams-person" { teamsPeople(store) }
        if screen == "p-goesby" {
            var list = store.people
            if let i = list.firstIndex(where: { $0.name == "Ravi Shah" }) { list[i].called = "MAJ Shah"; list[i].also = ["Ray"] }
            store.setPeople(list)
        }
        if screen.hasPrefix("p-give") {
            // An email read an hour ago, and a photo with a word he can't read (0.52).
            var m = Meeting.new(startedAt: now.addingTimeInterval(-3600))
            m.title = "Ravi\u{2019}s email"
            m.endedAt = m.startedAt
            m.given = Given(kind: .email, from: "Ravi Shah")
            m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt, transcript: giveEmail(now))]
            m.summary = "- Ravi writes that the cutover moves a week"
            m.record = MeetingRecord(decisions: [], openQuestions: ["Does training move too?"], risks: [], projects: ["Orion"])
            m.actions = [ActionItem(id: UUID(), text: "Send the site leads a new notice", done: false, owner: "you", due: now.addingTimeInterval(10 * day).formatted(short), mine: true),
                         ActionItem(id: UUID(), text: "Rerun the copy test", done: false, owner: "Kim Park")]
            store.save(m)
            var refs: [String: UUID] = [:]
            if let i = p.items.firstIndex(where: { $0.text.hasPrefix("Cutover") }) {
                p.items[i].text = "Cutover \(now.addingTimeInterval(13 * day).formatted(short))"
                p.items[i].previousText = nil
                refs["m1"] = p.items[i].id
            }
            p = StatusBook.apply(StatusBook.Update(level: p.level, note: p.note, changes: [
                .init(action: .update, ref: "m1", kind: .milestone, text: "Cutover \(now.addingTimeInterval(20 * day).formatted(short))", heard: "the cutover moves one week"),
                .init(action: .add, ref: nil, kind: .risk, text: "The old license ends before training is done", heard: "the old license ends at the end of the month")], gaps: []),
                to: p, meetingID: m.id, meetingTitle: m.title, date: m.startedAt, sentRefs: refs)
            if let c = p.items.first(where: { $0.text.hasPrefix("Cutover") }), let t = p.items.first(where: { $0.kind == .milestone && $0.text.hasPrefix("Train") }) {
                p.needs.append(.init(from: WorkStep.ref(c.id), to: WorkStep.ref(t.id), state: .yes, at: now))
            }
            store.saveProject(p)
            var w = Meeting.new(startedAt: now.addingTimeInterval(-1800))
            w.title = "Whiteboard photo"
            w.endedAt = w.startedAt
            w.given = Given(kind: .photo, unsure: [.init(id: 1, near: "2. Test on [?1]", guesses: ["stage", "storage"])])
            w.laps = [Lap(id: UUID(), number: 1, startedAt: w.startedAt, endedAt: w.startedAt, transcript: "Vega launch\n1. Access list: Priya, Friday\n2. Test on [?1]\n3. Go or no go")]
            store.save(w)
            settledID = screen == "p-give-unsure" ? w.id : m.id
            return
        }
        if screen.hasPrefix("p-settle") || screen == "p-approve" {
            var m = Meeting.new(startedAt: now.addingTimeInterval(-3600))
            m.title = "Orion sync"
            m.endedAt = now.addingTimeInterval(-1800)
            m.summary = "- The cutover moves a week"
            m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion"])
            m.actions = [ActionItem(id: UUID(), text: "Write the rollback plan", done: false, owner: "Ravi Shah", due: now.addingTimeInterval(4 * day).formatted(short))]
            if screen == "p-settle-tell" || screen == "p-approve" {
                m.actions?.append(ActionItem(id: UUID(), text: "Get the legal date", done: false, owner: "Dana Reyes"))
                m.actions?.append(ActionItem(id: UUID(), text: "Update the test script", done: false, owner: "Priya Shah"))
            }
            store.save(m)
            p.level = .onTrack
            var refs: [String: UUID] = [:]
            if let i = p.items.firstIndex(where: { $0.text.hasPrefix("Cutover") }) {
                p.items[i].text = "Cutover \(now.addingTimeInterval(13 * day).formatted(short))"
                p.items[i].previousText = nil
                refs["m1"] = p.items[i].id
            }
            p = StatusBook.apply(StatusBook.Update(level: .atRisk, note: p.note, changes: [
                .init(action: .update, ref: "m1", kind: .milestone, text: "Cutover \(now.addingTimeInterval(20 * day).formatted(short))", heard: "we need one more week"),
                .init(action: .add, ref: nil, kind: .decision, text: "Two hours of downtime is fine", heard: "two hours is fine")], gaps: []), to: p, meetingID: m.id, meetingTitle: m.title, date: m.startedAt, sentRefs: refs)
            store.saveProject(p)
            settledID = m.id
        } else if screen == "p-ready" {
            p.items.append(.init(id: UUID(), kind: .risk, text: "The login rule may block the copy", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roam: "owned", roamOwner: "Owen Clark", likelihood: 3, impact: 3, area: "Security"))
            store.saveProject(p)
        } else if screen.hasPrefix("p-thing") {
            seedThing(store, now)
        } else if screen.hasPrefix("p-import") {
            seedImport(store, now)
        } else if screen.hasPrefix("p-jira"), !screen.hasPrefix("p-jirafix") {
            seedPictureJira(store, now)
        } else if screen == "p-risks" {
            func risk(_ t: String, _ page: String, _ owner: String?, _ roam: String?) {
                guard var s = store.project(named: page) else { return }
                s.items.append(.init(id: UUID(), kind: .risk, text: t, heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roam: roam, roamOwner: owner))
                store.saveProject(s)
            }
            risk("Access may slip", "Lyra", nil, nil)
            risk("Legal is slow", "Orion", "Dana Reyes", "owned")
            risk("Copy fails on big tables", "Orion", "Ravi Shah", "mitigated")
            risk("Demo without live data", "Vega", "you", "mitigated")
        }
    }

    /// One milestone with everything that goes with it: an action, a risk, a question, a ticket, and what waits on it (0.71).
    @MainActor private static func seedThing(_ store: MeetingStore, _ now: Date) {
        func at(_ d: Double) -> Date { Calendar.current.startOfDay(for: now).addingTimeInterval(d * 86_400 + 43_200) }
        guard var p = store.project(named: "Orion") else { return }
        let m = store.keptMeetings.max { $0.startedAt < $1.startedAt }
        func heard(_ t: String, _ d: Double) -> ProjectStatus.Source { .init(meetingID: m?.id ?? UUID(), meetingTitle: "Orion standup", date: at(d), heard: t) }
        func words(_ t: String, _ d: Double) -> String { MilestoneEdit.dated(t, at(d)) }
        let first = heard("Done by the \(Calendar.current.component(.day, from: at(-3)))th", -16), then = heard("I should have it sometime next week", -2)
        let big = ProjectStatus.Item(id: UUID(), kind: .milestone, text: words("Monitoring", 6), heardCount: 2, confirmed: true, closed: false, sources: [first, then], updatedAt: at(-2), roamOwner: "Ravi Shah", jiraKey: "ORI-12",
                                     versions: [.init(text: words("Monitoring", -3), owner: nil, at: at(-16), source: first), .init(text: words("Monitoring", 6), owner: "Ravi Shah", at: at(-2), source: then)])
        let load = ProjectStatus.Item(id: UUID(), kind: .milestone, text: words("Load test", 9), heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roamOwner: "Dana Reyes")
        let risk = ProjectStatus.Item(id: UUID(), kind: .risk, text: "No one sees problems early", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roamOwner: "Ravi Shah")
        p.items = [big, load, risk]
        p.gaps = ["Is monitoring ready for the first users?", "Who runs monitoring at night?"]
        p.gapStates = []
        store.saveProject(p)
        var t = JiraItem(key: "ORI-12", summary: "Set up monitoring", type: "Story", status: "In Progress")
        t.projectName = "Orion"
        store.importJira([t], source: "one.csv")
        store.changeThreads { b in
            b.join(.line(big.id), .jira("ORI-12"), at: now)
            b.join(.line(big.id), .line(risk.id), at: now)
            b.join(.line(big.id), .question(p.gaps[0], project: "Orion"), at: now)
            b.link(.line(big.id), .line(load.id), .blocks, state: .confirmed, at: now)
        }
    }

    /// Two imports, a week apart in what they say: dates that moved, one the user set, one finished and one missing (0.70).
    @MainActor private static func seedImport(_ store: MeetingStore, _ now: Date) {
        func at(_ d: Double) -> Date { Calendar.current.startOfDay(for: now).addingTimeInterval(d * 86_400 + 43_200) }
        func ticket(_ n: Int, _ text: String, _ end: Double?, _ status: String = "In Progress") -> JiraItem {
            var i = JiraItem(key: "ORI-\(n)", summary: text, type: "Epic", status: status)
            i.projectName = "Orion"; i.targetEnd = end.map(at)
            return i
        }
        guard var p = store.project(named: "Orion") else { return }
        func line(_ text: String, _ day: Double, _ key: String?, _ who: String) -> ProjectStatus.Item {
            .init(id: UUID(), kind: .milestone, text: MilestoneEdit.dated(text, at(day)), heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roamOwner: who, jiraKey: key, reportUses: key == nil ? nil : "jira")
        }
        let first = line("First users", 6, "ORI-31", "Dana Reyes"), files = line("Files moved over", 5, "ORI-32", "Ravi Shah"), load = line("Load test", 8, nil, "Ravi Shah")
        let training = line("Training starts", 20, "ORI-40", "Priya Shah"), alarms = line("Monitoring set up", 2, "ORI-12", "Ravi Shah"), guide = line("Help guide", 12, "ORI-50", "Dana Reyes")
        p.items = [first, files, load, training, alarms, guide]
        store.saveProject(p)
        store.importJira([ticket(31, "First users", 6), ticket(32, "Move the files", 5), ticket(40, "Training", 20), ticket(12, "Monitoring", 2), ticket(50, "Help guide", 12)], source: "first.csv")
        store.setMilestoneDate(training.id, at(21), in: "Orion")
        store.changeThreads { $0.link(.line(files.id), .line(load.id), .blocks, state: .confirmed, at: now) }
        store.importJira([ticket(31, "First users", 13), ticket(32, "Move the files", 12), ticket(40, "Training", 28), ticket(12, "Monitoring", 2, "Done")], source: "second.csv")
    }

    /// Three small projects in Jira: one with a placeholder date on 15 items, one fine, one with late ones.
    @MainActor private static func seedPictureJira(_ store: MeetingStore, _ now: Date) {
        let cal = Calendar.current, day: TimeInterval = 86_400
        let month = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        func at(_ part: Double) -> Date { cal.startOfDay(for: month.addingTimeInterval(part * 121 * day)) }
        func short(_ d: Date) -> String { "\(cal.component(.day, from: d)) \(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][cal.component(.month, from: d) - 1])" }
        func item(_ key: String, _ name: String, _ text: String, _ due: Date?, from: Double? = nil, status: String = "In Progress") -> JiraItem {
            var i = JiraItem(key: key, summary: text, type: "Epic", status: status)
            i.projectName = name; i.targetEnd = due; i.targetStart = from.map(at); i.assignee = "Ravi Shah"; i.parent = key.prefix(3) + "-1"
            return i
        }
        var items: [JiraItem] = [("ORI", "Orion"), ("LYR", "Lyra"), ("VEG", "Vega")].map { k, n in var i = item(k + "-1", n, "\(n) work", nil); i.type = "Initiative"; i.parent = nil; return i }
        items.append(item("ORI-10", "Orion", "Vendor list agreed", at(0.26), from: 0.04))
        let work = ["Copy test", "Training", "Login rule", "Help desk guide", "Rollback plan", "Old reports", "Data owners", "Backups", "Alerts", "Test users", "Access list", "Help pages", "Support hours", "Final check", "Sign-off"]
        for (n, w) in work.enumerated() {
            let real = at(0.52).addingTimeInterval(Double(6 + n) * day)
            items.append(item("ORI-\(37 + n)", "Orion", n < 9 ? "\(w), \(short(real.addingTimeInterval(-7 * day))) - \(short(real))" : w, at(0.52), from: 0.34))
        }
        items.append(item("ORI-60", "Orion", "Close out", at(0.84), from: 0.6))
        items.append(item("LYR-10", "Lyra", "First demo", at(0.38), from: 0.12)); items.append(item("LYR-11", "Lyra", "Second demo", at(0.68), from: 0.48))
        for n in 0..<17 { items.append(item("VEG-\(20 + n)", "Vega", "Pilot step \(n + 1)", now.addingTimeInterval(-Double(3 + n) * day), status: "To Do")) }
        items.append(item("VEG-60", "Vega", "Pilot", at(0.6), from: 0.3))
        if var o = store.project(named: "Orion") {
            for (text, who, at) in [("Copy test \(now.addingTimeInterval(16 * day).formatted(.dateTime.month(.abbreviated).day()))", "Ravi Shah", "Orion sync"), ("Training \(now.addingTimeInterval(24 * day).formatted(.dateTime.month(.abbreviated).day()))", "Priya Shah", "Lyra standup")] {
                o.items.append(.init(id: UUID(), kind: .milestone, text: text, heardCount: 1, confirmed: true, closed: false, sources: [.init(meetingID: UUID(), meetingTitle: at, date: now, heard: nil)], updatedAt: now, roamOwner: who))
            }
            store.saveProject(o)
        }
        store.changeJira("Sample") { b in
            b.items = items
            b.importedAt = now.addingTimeInterval(-3600)
            if ["p-jira", "p-jiraone"].contains(screen) {
                for n in 0..<3 { b.changes.append(JiraChange(kind: .update, key: "VEG-\(30 + n)", field: JiraBook.targetEnd, to: JiraBook.dayText(at(0.8)), why: "Decided in your review")) }
                UserDefaults.standard.set("\(Int(now.addingTimeInterval(-3600).timeIntervalSince1970))|3", forKey: "jiraReviewed")
            }
            if ["p-jiradone", "p-jiramail", "p-jiraproof"].contains(screen) {
                let sent: Date? = screen == "p-jiraproof" ? now.addingTimeInterval(-day) : nil
                for n in 0..<21 {
                    let made = n == 20
                    b.changes.append(JiraChange(kind: made ? .create : .update, key: made ? "NEW-1" : items[n + 4].key, field: n == 1 ? "Assignee" : JiraBook.targetEnd, to: JiraBook.dayText(at(0.6)), why: "Decided in your review", sentAt: sent))
                }
                var new = item("NEW-1", "Orion", "Extra training day", at(0.7)); new.proposed = true; new.projectKey = "ORI"; b.items.append(new)
                if screen == "p-jiraproof" { b.changes = [b.changes[4], b.changes[1]]; b.lastDiff = JiraDiff(proof: JiraProof(sent: 21, missing: b.changes.map(\.id))) }
                else { let cards = JiraReview.cards(b, now: now).map(\.id); b.snoozed = cards + cards.prefix(2).map { JiraBook.skip + $0 } }
            }
        }
    }

    /// Old recordings from another recorder, all made up (0.30).
    static var oldRecordings: [OldRecording] {
        func talk(_ from: Double, _ to: Double, _ words: [String]) -> [OldRecording.Speech] {
            stride(from: from, to: to - 20, by: 30).enumerated().map { i, t in
                OldRecording.Speech(s: t, e: t + 26, w: "Speaker \(i % 3 + 1)", t: i * 30 + 60 > Int(to - from) ? "Thanks everyone, bye." : words[i % words.count])
            }
        }
        let cal = Calendar.current
        func on(_ back: Int, _ hour: Int, _ minute: Int = 0) -> Date { cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: -back, to: Date())!)! }
        let words = ["ORION still needs the CAB approval before the cutover.", "The copy test has to pass twice first.", "LYRA can use the same help desk page.", "Let's write down who tells the help desk."]
        var out = [OldRecording(id: "a", title: "Design sync", start: on(75, 13, 3), seconds: 8760,
                                speech: talk(0, 2520, words) + talk(3000, 5880, ["The vendor can start in January.", "We need the ORION price list first."]) + talk(6360, 8760, words), summary: "The design, a vendor call and the release plan."),
                   OldRecording(id: "b", title: "Planning", start: on(40, 9), seconds: 10_620, speech: talk(0, 5400, words) + talk(5700, 10_620, words), summary: "Planning for the next quarter."),
                   OldRecording(id: "c", title: "Workshop", start: on(93, 10), seconds: 8280, speech: talk(0, 8280, words), summary: "How the help desk works today.")]
        for n in 0..<22 {
            let about = n % 3 == 0 ? "LYRA" : n % 3 == 1 ? "ORION" : "VEGA"
            out.append(OldRecording(id: "s\(n)", title: "\(about) check-in", start: on(8 + n * 4, 11), seconds: 1500, speech: talk(0, 1500, words), summary: "\(about) is moving along."))
        }
        return out
    }

    /// A sample ORION status page: two meetings folded in, one change waiting for a yes (0.8).
    static func projectStatus() -> ProjectStatus {
        let day: TimeInterval = 86_400
        let m1 = UUID(), m2 = pastID   // so ending the sample meeting has changes to go through (0.12)
        let first = StatusBook.Update(level: .onTrack, note: "Cutover planned for Friday night.", changes: [
            .init(action: .add, ref: nil, kind: .milestone, text: "Database cutover Friday night", heard: "copy Friday, switch Monday"),
            .init(action: .add, ref: nil, kind: .milestone, text: "Sprint 14 demo Jan 6", heard: nil),
            .init(action: .add, ref: nil, kind: .risk, text: "One DBA for cutover week", heard: nil),
            .init(action: .add, ref: nil, kind: .decision, text: "Search story moves to Sprint 15", heard: "drop search this sprint")],
            gaps: [])
        var s = StatusBook.apply(first, to: ProjectStatus(name: "ORION", updatedAt: Date()), meetingID: m1,
                                 meetingTitle: "Sprint review", date: Date().addingTimeInterval(-4 * day))
        for p in s.proposals where p.action != .status { s = StatusBook.confirm(p.id, in: s) }
        s.proposals.removeAll()
        let second = StatusBook.Update(level: .atRisk, note: "The cutover slipped a week after the copy test failed. CAB approval for the new date is the blocker.", changes: [
            .init(action: .update, ref: "m1", kind: nil, text: "Database cutover Jan 9", heard: "realistically the 9th now"),
            .init(action: .add, ref: nil, kind: .risk, text: "Copy test failed; cause not found yet", heard: "the copy test failed last night"),
            .init(action: .add, ref: nil, kind: .ask, text: "CAB to set the cutover date", heard: nil),
            .init(action: .again, ref: "r1", kind: nil, text: "", heard: nil)],
            gaps: ["No CAB date for the cutover.", "Who owns the copy-test fix?"])
        return StatusBook.apply(second, to: s, meetingID: m2, meetingTitle: "Standup", date: Date().addingTimeInterval(-3600))
    }

    /// A list to check (0.78).
    static let goesByList = "Kim Park = KP\nMarcus Lee = Mack; Mark Lee\nOwen Clark = ?"
    /// A whiteboard in the box, made up, for a picture of a message with a photo (0.78).
    static var attaching: Bool { isOn && UserDefaults.standard.bool(forKey: "demoAttach") }
    static func board() -> GiveDraft? {
        let w = 720, h = 900
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 0.96, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setStrokeColor(CGColor(gray: 0.2, alpha: 1)); c.setLineWidth(8)
        for r in [CGRect(x: 90, y: 640, width: 200, height: 130), CGRect(x: 430, y: 640, width: 200, height: 130), CGRect(x: 430, y: 380, width: 200, height: 130)] { c.stroke(r) }
        c.move(to: CGPoint(x: 290, y: 705)); c.addLine(to: CGPoint(x: 430, y: 705)); c.move(to: CGPoint(x: 530, y: 640)); c.addLine(to: CGPoint(x: 530, y: 510)); c.strokePath()
        for (y, l) in [(280, 420), (200, 340), (120, 250)] { c.move(to: CGPoint(x: 90, y: y)); c.addLine(to: CGPoint(x: 90 + l, y: y)) }
        c.strokePath()
        guard let image = c.makeImage() else { return nil }
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, nil)
        guard CGImageDestinationFinalize(d), let jpeg = PhotoStore.scaledJPEG(out as Data) else { return nil }
        var g = GiveDraft()
        g.photos = [jpeg]
        return g
    }
    /// What a question gets in a picture on any screen: "working" or "written" (0.78).
    static var answering: String { isOn ? UserDefaults.standard.string(forKey: "demoAnswer") ?? "" : "" }
    static let changesID = UUID()
    static let askingID = UUID()

    /// Someone asks who has no team (0.27).
    @MainActor
    static func seedAsking(_ store: MeetingStore) {
        store.setPeople([Person(name: "Ravi S.", role: "Database lead"), Person(name: "Priya Shah", role: "Leads Testing"), Person(name: "Luis Vega", role: "Infrastructure lead"),
                         Person(name: "Kim Park", role: "Program manager")])
        var d = Discussion(scope: .all)
        d.id = askingID
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date().addingTimeInterval(-600), question: "Who leads Database?", answer: "Ravi S. leads Database, and nobody else is listed in it.")]
        store.saveDiscussion(d)
    }

    static let askingReply = """
    Three people aren't in a team yet. Two have a role that names one, so you can add them both at once:

    - **Priya S.** leads Testing
    - **Luis V.** leads Infrastructure

    **Kim P.** is a program manager, and nothing says which team that belongs to.
    CHANGE {"do": "team", "name": "Priya S.", "value": "Testing"}
    CHANGE {"do": "team", "name": "Luis V.", "value": "Infrastructure"}
    """

    /// Risks that aren't (0.25).
    @MainActor
    static func seedRiskCheck(_ store: MeetingStore) {
        guard var p = store.project(named: "ORION") else { return }
        let src = [ProjectStatus.Source(meetingID: pastID, meetingTitle: "Standup", date: Date().addingTimeInterval(-4 * 86_400), heard: "the copy test failed last night")]
        func risk(_ t: String) -> ProjectStatus.Item { .init(id: UUID(), kind: .risk, text: t, heardCount: 1, confirmed: true, closed: false, sources: src, updatedAt: Date()) }
        let a = risk("The copy test failed"), b = risk("We don't know who approves the date"), c = risk("Waiting for security to sign off"),
            d = risk("Migrations are always hard"), e = risk("If Ravi is out, nobody can run the cutover")
        p.items = p.items.filter { $0.kind != .risk } + (screen == "notrisk" ? [a] : [a, b, c, d, e])
        p.proposals.removeAll()
        store.saveProject(p)
        RiskChecker.shared.seed([
            a.id: .init(kind: .issue, why: "It already happened, on Dec 21.", text: "Find out why the copy test failed", leaves: "If the copy fails again, the cutover slips past Jan 9"),
            b.id: .init(kind: .question, why: "Nothing uncertain ahead, just not known.", text: "Who approves the cutover date?"),
            c.id: .init(kind: .dependency, why: "It's holding up the design review.", text: "Security signs off"),
            d.id: .init(kind: .worry, why: "No date, cost or scope named."),
            e.id: .init(kind: nil, why: "")])
    }

    /// What's said in the pictures (0.24; one voice from 0.71).
    static let morning: [MorningShow.Chapter] = [
        .init(title: "ORION and the January 9th date", lines: [
            .init(text: "ORION is at risk this morning. The copy test failed, so the cutover is now January 9th."),
            .init(text: "The new date needs approval from the change board, and nobody has a day for that yet. Nobody has the fix for the copy test either.")]),
        .init(title: "What you owe", lines: [
            .init(text: "One thing is yours to move today. Send Priya the new training dates. She can't book the room without them.")]),
        .init(title: "What went quiet", lines: [
            .init(text: "The vendor demo for BEACON hasn't come up since December 12th. It was already moved once, so it's worth a short question today.")])]

    /// A conversation that proposes changes to risks (0.17).
    @MainActor
    static func seedChanges(_ store: MeetingStore) {
        guard var p = store.project(named: "ORION") else { return }
        func risk(_ t: String) -> ProjectStatus.Item { .init(id: UUID(), kind: .risk, text: t, heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date()) }
        let one = risk("One database admin for cutover week"), two = risk("No backup if the database admin is out"), three = risk("Holiday cover isn't agreed")
        p.items = p.items.filter { $0.kind != .risk } + [one, two, three]
        store.saveProject(p)
        var merge = ChatChange(kind: "merge_lines", project: p.name, itemID: one.id, item: one.text, from: "ORION, risk")
        merge.with = [two.id]; merge.also = [two.text]; merge.owner = "Luis Vega"; merge.column = "owned"
        merge.value = "Only one database admin for cutover week, with no backup"
        var owner = ChatChange(kind: "risk_owner", project: p.name, itemID: three.id, item: three.text, from: "ORION, risk")
        owner.value = "Marcus Lee"
        var talk = Discussion(scope: .project(p.name))
        talk.id = changesID
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: "The two risks about the database admin are the same thing. Merge them and give it to Luis.",
                                   answer: "Both are about having one person for the cutover. Here is how I would put it.")
        turn.changes = screen == "manycards" ? [merge, owner] : [merge]
        talk.turns = [turn]
        store.saveDiscussion(talk)
    }

    /// Actions nobody has mentioned for a while, with one follow-up already written (0.20).
    @MainActor
    static func seedQuiet(_ store: MeetingStore) {
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-9 * 86_400))
        m.title = "Vendor sync"
        m.endedAt = m.startedAt.addingTimeInterval(1800)
        m.summary = "- The review waits on the vendor list"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["ORION"])
        let list = ActionItem(id: UUID(), text: "Send the vendor list", done: false, owner: "Dana Reyes")
        m.actions = [list, ActionItem(id: UUID(), text: "Approve the copy window", done: false, owner: "Marcus Lee"), ActionItem(id: UUID(), text: "Share the training dates with Priya", done: false, owner: "Pat", mine: true)]
        store.save(m)
        var d = Discussion(scope: .meeting(m.id))
        d.actionID = list.id
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: FollowUps.marker, answer: "Here's a draft.")
        t.draft = MailDraft(kind: .email, to: ["Dana Reyes"], subject: "Vendor list", body: "Hi Dana,\n\nChecking on the vendor list. We can't book the review until we have it. Is anything in the way, or could you send it by Tuesday?\n\nThanks,\nPat")
        d.turns = [t]
        store.saveDiscussion(d)
        if var p = store.project(named: "BEACON") { p.lastMeetingDate = Date().addingTimeInterval(-16 * 86_400); store.saveProject(p) }
        store.changeLearned { $0.settle("never:Luis Vega") }
    }

    /// Made-up Jira items and a plan (0.23).
    @MainActor
    static func seedTriage(_ store: MeetingStore) {
        func item(_ n: Int, _ t: String, _ type: String = "Story", _ priority: String, _ ago: Double, _ change: (inout JiraItem) -> Void = { _ in }) -> JiraItem {
            var i = JiraItem(key: "ORION-\(n)", summary: t, type: type, status: "To Do")
            i.projectName = "ORION"; i.priority = priority; i.created = Date().addingTimeInterval(-ago * 86_400)
            change(&i)
            return i
        }
        store.importJira([
            item(214, "Search shows closed records", "Bug", "Medium", 2) { $0.description = "Closed records come up first."; $0.components = ["Database"] },
            item(215, "Add a help link", "Story", "High", 1),
            item(97, "Rewrite the export screen", "Story", "High", 214) { $0.description = "Old one." },
            item(131, "Export runs slowly on Mondays", "Bug", "High", 160), item(129, "Export runs slowly", "Bug", "High", 190) { $0.assignee = "Ravi S." },
            item(201, "Fix the failed copy test", "Task", "High", 20) { $0.assignee = "Ravi S."; $0.sprint = "Sprint 14" },
            item(202, "Copy the database", "Task", "High", 30) { $0.links = [JiraLink(relation: "depends on", key: "ORION-201")]; $0.targetEnd = Date().addingTimeInterval(10 * 86_400) },
            item(188, "New colors on the home page", "Story", "High", 90), item(150, "Clean up test accounts", "Task", "Low", 143)], source: "sample.csv")
        guard screen != "triagenoplan" else { return }
        store.savePlan(PIPlan(name: "PI 7", start: Date().addingTimeInterval(-7 * 86_400), end: Date().addingTimeInterval(60 * 86_400), objectives: [
            Objective(title: "Cut over the database copy", team: "ORION", value: 9, iteration: "Iteration 2", keys: ["ORION-201", "ORION-202"]),
            Objective(title: "Search no longer shows closed records", team: "ORION", value: 7, iteration: "Iteration 3"),
            Objective(title: "Training for 40 users", team: "BEACON", value: 5), Objective(title: "New home page", team: "BEACON", committed: false, value: 4)]))
    }

    /// One of each ready-made job, and what was done without asking (0.22).
    @MainActor
    static func seedJobs(_ store: MeetingStore) {
        guard let p = store.project(named: "ORION") else { return }
        func ids(_ k: ProjectStatus.Kind) -> [UUID] { p.items.filter { $0.kind == k }.map(\.id) }
        let met = store.keptMeetings.map(\.id)
        func run(_ k: JobKind, _ title: String, _ parts: [JobPart], lead: String? = nil, read: Int? = nil) -> JobRun { JobRun(kind: k, title: title, project: k == .themes ? nil : "ORION", lead: lead, parts: parts, read: read) }
        store.changeWork { b in
            b.runs = [
                run(.premortem, "Pre-mortem for ORION", [
                    JobPart(title: "The only database admin was out", text: "Nobody could finish the copy that week, and no backup was named.", items: Array(ids(.risk).prefix(1)), next: .init(label: "Name a backup", action: "Train a second database admin by Friday", owner: nil)),
                    JobPart(title: "The date moved again", text: "The copy test failed once already, and approval came late.", items: ids(.milestone), next: .init(label: "Ask for approval", action: "Ask for approval of the new date", owner: nil), added: true)]),
                run(.agenda, "Agenda: Sprint review", [
                    JobPart(title: "Copy test: what failed", text: "Ravi leads. Decide: fix or replace", minutes: 10), JobPart(title: "The cutover date", text: "Marcus leads. Decide: keep or move", minutes: 10),
                    JobPart(title: "Who tells training", text: "Leave with a name", minutes: 5), JobPart(title: "Read the actions back", minutes: 5)], lead: "Leave with a yes or no on the cutover date."),
                run(.themes, "What keeps coming up", [
                    JobPart(title: "Waiting on approvals", text: "It cost days each time, and nobody has it.", meetings: Array(met.prefix(2)), next: .init(label: "Give it to someone", action: "Find one person to chase approvals", owner: nil))], read: max(2, met.count)),
                run(.audiences, "ORION for Leaders, The team and The customer", [
                    JobPart(group: "Leaders", title: "", text: "ORION is at risk. The cutover moved after a failed test. We need approval of the new date this week.", leftOut: "Who has the fix."),
                    JobPart(group: "The team", title: "", text: "The copy test runs again on Saturday. Ravi has the fix. There's no backup for the database work yet."),
                    JobPart(group: "The customer", title: "", text: "The cutover has a new date, so the data can be tested once more first.", leftOut: "That approval came late.")]),
                run(.retro, "Retrospective for ORION", [
                    JobPart(group: "Went well", title: "Search moved out early", text: "So the sprint could finish.", items: ids(.decision)), JobPart(group: "Got in the way", title: "One person holds the database work", items: Array(ids(.risk).prefix(1))),
                    JobPart(group: "Try next", title: "Ask for approval at planning", text: "Not in the last week.", next: .init(label: "Add it", action: "Ask for approval at sprint planning", owner: nil))])]
            b.did = [Did(rule: .date, title: "Sprint 14 demo Jan 6", detail: "Heard in Sprint review and Standup", project: "ORION"), Did(rule: .line, title: "Search story moves to Sprint 15", detail: "Heard in Sprint review and Standup", project: "ORION")]
            b.set("feature:alone", true)
            for k in [JobKind.premortem, .agenda, .agenda] { b.used(k.key, calls: 1, device: "demo") }
            for f in Feature.allCases { b.set("since:" + f.rawValue, true, now: Date().addingTimeInterval((screen == "features" ? -3 : -15) * 86_400)) }
        }
    }

    /// A conversation about one project, left a few days ago.
    @MainActor
    static func seedThread(_ store: MeetingStore) {
        var d = Discussion(scope: .project("ORION"), now: Date().addingTimeInterval(60))
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date().addingTimeInterval(-3 * 86_400), question: "Why did the date move?", answer: "Approval came late, so the cutover moved by four days. It was said in the Sprint review.")]
        store.saveDiscussion(d)
    }

    /// Slides, how it got here, and practice with one answer given (0.21).
    @MainActor
    static func seedMade(_ store: MeetingStore) {
        guard let p = store.project(named: "ORION") else { return }
        func ids(_ k: ProjectStatus.Kind) -> [UUID] { p.items.filter { $0.kind == k }.map(\.id) }
        func day(_ ago: Double) -> String { Date().addingTimeInterval(-ago * 86_400).formatted(.dateTime.month(.abbreviated).day()) }
        let dates = ids(.milestone), risks = ids(.risk), decisions = ids(.decision)
        store.changeMade { b in
            b.decks = [Deck(project: p.name, audience: .leaders, slides: [
                Slide(kind: .cover, title: "ORION is at risk, and needs one decision", points: [.init(lead: nil, text: "Status for leaders")], from: Array(dates.prefix(1))),
                Slide(kind: .dates, title: "The cutover moved after a failed test", points: [.init(lead: nil, text: "The copy test failed and needs a new run.")], from: dates),
                Slide(kind: .points, title: "One risk could move it again", points: [.init(lead: "One database admin.", text: "Nobody can stand in that week."), .init(lead: "The test needs a rerun.", text: "It runs again on Saturday.")], from: risks),
                Slide(kind: .points, title: "We need approval for the new date", points: [.init(lead: nil, text: "Approve the copy window this week, or the cutover moves again.")], from: ids(.ask))])]
            b.stories = [Story(project: p.name, beats: [
                .init(day: day(4), title: "It started with a Friday cutover", text: "The first plan was to copy Friday and switch Monday.", from: dates.first),
                .init(day: day(4), title: "Search moved out", text: "The team moved the search story to Sprint 15.", from: decisions.first),
                .init(day: day(0), title: "The copy test failed", text: "The cutover has a new date.", from: dates.last)])]
            b.practices = [Practice(project: p.name, rounds: [
                .init(question: "Who can take over if your one database admin is out?", from: risks),
                .init(question: "This date already moved. Why should I believe the new one?", from: dates),
                .init(question: "What do you need from me, and by when?", from: ids(.ask)),
                .init(question: "What happens to users if the copy fails again?", from: []),
                .init(question: "Why was search dropped?", from: decisions)])]
            b.practices[0].rounds[0].answer = "Ravi is our only one. We're training a second person this week."
            b.practices[0].rounds[0].landed = "Clear on the plan. You didn't say when the second person is ready."
            b.practices[0].rounds[0].tryThis = "We'll have a second person ready before the cutover."
        }
    }

    /// Corrections made more than once, ratings, a date that moved twice and decisions to check (0.18).
    @MainActor
    static func seedLearned(_ store: MeetingStore) {
        guard var p = store.project(named: "ORION") else { return }
        let day: TimeInterval = 86_400, f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        func from(_ ago: Double, _ title: String, _ heard: String? = nil) -> ProjectStatus.Source { .init(meetingID: UUID(), meetingTitle: title, date: Date().addingTimeInterval(-ago * day), heard: heard) }
        func on(_ n: Double) -> String { "Vendor cutover " + Date().addingTimeInterval(n * day).formatted(f) }
        let first = from(26, "Kickoff", "let's aim for the first week"), second = from(4, "Vendor sync", "we're still waiting on approval"), third = from(0.1, "Standup", "the copy test failed and needs a new run")
        var date = ProjectStatus.Item(id: UUID(), kind: .milestone, text: on(20), heardCount: 1, confirmed: true, closed: false, sources: [first, second, third], updatedAt: third.date)
        date.versions = [.init(text: on(10), at: first.date, source: first), .init(text: on(14), at: second.date, source: second), .init(text: on(20), at: third.date, source: third)]
        func decided(_ t: String, _ s: ProjectStatus.Source) -> ProjectStatus.Item { .init(id: UUID(), kind: .decision, text: t, heardCount: 1, confirmed: true, closed: false, sources: [s], updatedAt: s.date) }
        let quiet = decided("Test with real data only", from(45, "Design review")), old = decided("Go live on a Friday night", from(22, "Kickoff"))
        var new = decided("Go live on a Tuesday morning", from(0.1, "Standup"))
        new.mayReplace = old.id
        p.items += [date, quiet, old, new]
        store.saveProject(p)
        store.changeLearned { b in
            for _ in 0..<4 { b.corrections.append(Correction(kind: .words, place: UUID(), from: "the vendor", to: "Northwind", project: "ORION", meetingID: pastID)) }
            func rate(_ up: Bool, _ why: [String], _ t: String) { b.thumbs.append(Thumb(up: up, kind: "brief", target: UUID().uuidString, reasons: why, text: t)) }
            for _ in 0..<3 { rate(true, ["The question", "Short"], "The copy test failed, so Friday is unlikely. Ask: who decides if we move the date?") }
            rate(false, ["Too long"], "The team went through each step of the copy in order.")
            b.counts = [DayCount(day: Date().addingTimeInterval(-2 * day), device: "a", kept: 46, not: 6), DayCount(day: Date().addingTimeInterval(-40 * day), device: "a", kept: 31, not: 16)]
        }
        store.saveNote(StandingNote(text: "Database work goes to Ravi first.", scope: .everything))
    }

    /// Names the way a directory writes them, someone with two addresses, and a meeting to set up (0.16).
    @MainActor
    static func seedPeople(_ store: MeetingStore) {
        store.changeKnowHow { k in
            k.contacts = [Contact(name: "Lee, Marcus T CTR ORG HQ (USA)", email: "marcus.lee@example.com"), Contact(name: "Shah, Priya CTR ORG HQ (USA)", email: "priya.shah@example.com"),
                          Contact(name: "Vega, Luis", email: "luis.vega@example.com"), Contact(name: "Luis Vega", email: "lvega@partner.example.com"),
                          Contact(name: "Park, Kim (Contractor)", email: "kim.park@example.com"), Contact(name: "Ortiz, Sam J CTR ORG", email: "sam.ortiz@example.com")]
        }
        store.setPeople([Person(name: "Marcus Lee", role: "Security lead"), Person(name: "Luis Vega", role: "Infrastructure"), Person(name: "Owen Clark", role: "DevOps")])
        guard var m = store.meeting(pastID), let a = scheduled(store) else { return }
        m.attendees = ["Shah, Priya CTR ORG HQ (USA)", "Park, Kim (Contractor)", "Ortiz, Sam J CTR ORG", "Lee, Marcus T CTR ORG HQ (USA)"]
        store.save(m)
        var talk = Discussion(scope: .meeting(pastID))
        talk.actionID = a.id
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Schedule a meeting for this")
        turn.draft = MailDraft(kind: .meeting, to: ["Marcus Lee", "Luis Vega", "Luis", "Owen Clark", "Priya Shaw"], subject: "Rollback plan", length: "30 minutes",
                               purpose: "Agree who does what if the cutover has to be undone.", agenda: ["Who decides", "The steps back", "How long it takes"])
        talk.turns = [turn]
        store.saveDiscussion(talk)
    }

    @MainActor static func scheduled(_ store: MeetingStore) -> ActionItem? { store.meeting(pastID)?.actions?.first { $0.text.hasPrefix("Set up a session") } }

    /// A made-up product with its work split by functional area, and a team that was listed as a project (0.13).
    @MainActor
    static func seedAreas(_ store: MeetingStore) {
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        func day(_ n: Int) -> String { Date().addingTimeInterval(Double(n) * 86_400).formatted(f) }
        store.saveOrg(OrgDraft(areas: [
            FunctionalArea(name: "Operations", lead: "Marcus Lee", members: ["Sam Ortiz"]),
            FunctionalArea(name: "Cyber Security", lead: "Dana Reyes", members: []),
            FunctionalArea(name: "DevOps", lead: "Owen Clark", members: []),
            FunctionalArea(name: "Infrastructure", lead: "Luis Vega", members: []),
            FunctionalArea(name: "Data Engineering", lead: "Ravi S.", members: ["Priya Shah"]),
            FunctionalArea(name: "Product Enhancement", lead: "Kim Park", members: [])]))
        func add(_ kind: ProjectStatus.Kind, _ t: String, _ area: String, _ ref: String? = nil) -> StatusBook.Update.Change {
            var c = StatusBook.Update.Change(action: .add, ref: ref, kind: kind, text: t, heard: nil)
            c.area = area
            return c
        }
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-6 * 86_400))
        m.title = "LYRA planning"
        m.endedAt = m.startedAt.addingTimeInterval(1800)
        m.summary = "- The copy test is late"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["LYRA"])
        func act(_ t: String, _ who: String, _ area: String, _ due: Int) -> ActionItem {
            ActionItem(id: UUID(), text: t, done: false, owner: who, due: day(due), area: area)
        }
        m.actions = [act("Write the runbook", "Marcus Lee", "Operations", 6), act("Check the load balancer", "Sam Ortiz", "Infrastructure", 5),
                     act("Finish the copy test", "Ravi S.", "Data Engineering", 1), act("Tune the alert rules", "Sam Ortiz", "DevOps", 8),
                     act("Update the on-call guide", "Sam Ortiz", "Operations", 9), act("Prepare the pilot", "Kim Park", "Product Enhancement", 10)]
        store.save(m)
        var s = StatusBook.apply(.init(level: .atRisk, note: "The copy test is late.", changes: [
            add(.milestone, "Servers ready \(day(-5))", "Infrastructure", "new1"), add(.milestone, "Copy test \(day(-2))", "Data Engineering", "new2"),
            add(.milestone, "Cutover \(day(6))", "Infrastructure", "new3"), add(.milestone, "Runbook \(day(8))", "Operations", "new4"),
            add(.milestone, "Final review \(day(10))", "Cyber Security", "new5"), add(.milestone, "Pilot \(day(12))", "Product Enhancement", "new6"),
            add(.risk, "One person knows the network rules", "Infrastructure")], gaps: [],
            waits: [.init(ref: "new3", on: "new2", heard: "we can't switch until the copy works", agreed: true), .init(ref: "new4", on: "new3"),
                    .init(ref: "new6", on: "new5", heard: "no pilot before the security review", agreed: false)]),
            to: ProjectStatus(name: "LYRA", updatedAt: Date()), meetingID: m.id, meetingTitle: m.title, date: m.startedAt)
        if s.items.count > 1 { s.items[0].closed = true; s.items[0].updatedAt = Date().addingTimeInterval(-5 * 86_400) }
        for i in s.needs.indices.prefix(2) { s.needs[i].state = .yes }
        s.proposals = []
        store.saveProject(s)
        var t = StatusBook.apply(.init(level: .onTrack, note: "The team is busy with two products.", changes: [
            add(.milestone, "Dashboards for LYRA \(day(7))", "Operations"), add(.risk, "On-call is thin over the holidays", "Operations"),
            add(.milestone, "Alerting for ORION \(day(14))", "Operations"), add(.decision, "Weekly handover on Mondays", "Operations")], gaps: []),
            to: ProjectStatus(name: "OPS TEAM", updatedAt: Date()), meetingID: UUID(), meetingTitle: "Team sync", date: Date())
        t.proposals = []
        store.saveProject(t)
    }

    static let orgMapID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!
    static let processMapID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!

    /// A combined meeting, two maps and a Jira plan, all made up (0.15).
    @MainActor
    static func seedNewPages(_ store: MeetingStore) {
        seedAreas(store)
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-2 * 86_400))
        m.title = "Combined standup"
        m.endedAt = m.startedAt.addingTimeInterval(900)
        m.summary = "- Short standup before the break\n- LYRA: the copy test is late\n- BEACON: search is faster now"
        m.record = MeetingRecord(decisions: ["BEACON keeps the current search"], openQuestions: [], risks: [], projects: ["LYRA", "BEACON", "ORION"])
        m.actions = [ActionItem(id: UUID(), text: "Review the draft slides", done: false, mine: true),
                     ActionItem(id: UUID(), text: "Tune the search alerts", done: false, owner: "Sam Ortiz", due: Date().addingTimeInterval(6 * 86_400).formatted(f), project: "BEACON")]
        store.save(m)

        var o = WorkMap(kind: .organization, title: "Your organization")
        o.id = orgMapID
        func person(_ id: String, _ t: String, _ a: String, _ sure: Bool = true) { o.boxes.append(.init(id: id, title: t, detail: a, area: a, sure: sure)) }
        person("a", "Morgan Hale", "Program lead"); person("b", "Marcus Lee", "Operations"); person("c", "Luis Vega", "Infrastructure"); person("d", "Dana Reyes", "Cyber Security")
        person("e", "Sam Ortiz", "Operations"); person("f", "Owen Clark", "DevOps"); person("g", "Ravi Shah", "Data Engineering", false); person("h", "Kim Park", "Product")
        for (x, y) in [("a", "b"), ("a", "c"), ("a", "d"), ("b", "e"), ("c", "f")] { o.link(x, y, sure: true) }
        o.link("c", "g", sure: false)
        o.turns = [.init(mine: true, text: "Luis runs infrastructure. Owen is his."), .init(mine: false, text: "Ravi came up with Luis in 4 meetings. Does Ravi work for him too?")]
        o.choices = ["Yes", "No, for Dana"]

        var p = WorkMap(kind: .process, title: "Bringing on a customer")
        p.id = processMapID
        func step(_ id: String, _ t: String, _ a: String?, asks: Bool = false, _ sure: Bool = true) { p.boxes.append(.init(id: id, title: t, area: a, asks: asks, sure: sure)) }
        step("a", "Request comes in", "Operations"); step("b", "Security questions sent", "Cyber Security"); step("c", "Customer answers", "Customer")
        step("d", "Complete?", "Cyber Security", asks: true); step("e", "Space is set up", "Infrastructure"); step("f", "Data is checked", nil, false)
        p.link("a", "b", sure: true); p.link("b", "c", sure: true); p.link("c", "d", sure: true)
        p.link("d", "e", label: "Yes", sure: true); p.link("d", "c", label: "No", sure: true); p.link("e", "f", sure: false)
        p.turns = [.init(mine: true, text: "Security checks the answers. If anything is missing it goes back to the customer."), .init(mine: false, text: "Added. Who checks the data once it is copied?")]
        p.choices = ["Data Engineering", "Operations"]
        store.changeMaps { $0.maps = [o, p] }

        func item(_ key: Int, _ type: String, _ t: String, _ status: String = "To Do", _ due: Int? = nil, under: Int? = nil, who: String? = nil) -> JiraItem {
            var j = JiraItem(key: "LYRA-\(key)", summary: t, type: type, status: status)
            j.targetEnd = due.map { Date().addingTimeInterval(Double($0) * 86_400) }
            j.parent = under.map { "LYRA-\($0)" }
            j.assignee = who
            return j
        }
        var items = [item(1, "Initiative", "Move to the new site"), item(2, "Initiative", "Release and adoption"), item(3, "Initiative", "Data checks"), item(4, "Initiative", "Yearly audit"),
                     item(10, "Milestone", "Firewall rules", "To Do", -30, under: 1), item(11, "Epic", "Cutover", "In Progress", 15, under: 1, who: "Luis Vega"),
                     item(12, "Milestone", "First release", "To Do", -20, under: 2), item(13, "Milestone", "Training plan", "To Do", -16, under: 2),
                     item(14, "Epic", "Second release", "To Do", 52, under: 2), item(15, "Epic", "First checks", "To Do", 27, under: 3), item(16, "Epic", "On-call handover", "To Do")]
        for n in 0..<15 { items.append(item(20 + n, "Milestone", "Rollout step \(n + 1)", "To Do", 6, under: 2)) }
        for n in 0..<8 { items.append(item(40 + n, "Story", "Sample story \(n + 1)", n < 3 ? "Done" : "To Do", under: n < 5 ? 11 : 14)) }
        store.importJira(items, source: "sample.csv")
    }

    static let pastID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

    static func brief(_ what: String, stands: String, value: [String], topics: [String], questions: [String],
                      terms: [(String, String)] = [], headline: String, backTo: String? = nil) -> BriefData {
        var d = BriefData(what: what, stands: stands, value: value,
                          terms: terms.map { BriefData.Term(term: $0.0, meaning: $0.1) }, askedOfYou: nil,
                          headline: headline, facts: [], why: "", worthAsking: questions.first)
        d.topics = topics
        d.questions = questions
        d.backTo = backTo
        return d
    }

    static func pastMeetings() -> [Meeting] {
        let day: TimeInterval = 86_400
        var a = Meeting.new(startedAt: Date().addingTimeInterval(-4 * day))
        a.id = pastID
        a.title = "Sprint review · ORION"
        a.endedAt = a.startedAt.addingTimeInterval(45 * 60)
        a.summary = "- Database cutover planned for Friday night\n- Rollback owner still open\n- Three stories blocked on the move"
        a.record = MeetingRecord(decisions: ["Cutover Friday night"], openQuestions: ["Who owns the rollback plan?"],
                                 risks: ["Copy test not yet run"], projects: ["ORION"])
        a.actions = [ActionItem(id: UUID(), text: "Write the rollback plan", done: false, owner: "Ravi S.", due: "Thursday"),
                     ActionItem(id: UUID(), text: "Put the cutover on the CAB agenda", done: false, owner: "Pat", due: nil, mine: true),
                     ActionItem(id: UUID(), text: "Set up a session on the rollback plan", done: false, owner: "Pat", mine: true),
                     ActionItem(id: UUID(), text: "Check the login rule before the cutover", done: false, area: "Security"),
                     ActionItem(id: UUID(), text: "Try the copy on a smaller table first", done: false, kind: "maybe"),
                     ActionItem(id: UUID(), text: "Ask whether the demo can move a day", done: false, kind: "maybe")]
        var lap = Lap(id: UUID(), number: 1, startedAt: a.startedAt, endedAt: a.startedAt.addingTimeInterval(600),
                      transcript: "We plan to copy the database Friday night and switch Monday. Pat, can you put the cutover on the CAB agenda?")
        lap.briefData = brief("A plan to copy the database to a new server overnight, then switch the app to it.",
                              stands: "Agreed for Friday. Who owns the rollback is open.",
                              value: ["Ask who owns the rollback plan.", "Put the cutover on the CAB agenda."],
                              topics: ["Database cutover"], questions: ["Who owns the rollback plan?"],
                              terms: [("Cutover", "the moment the app switches to the new database")],
                              headline: "Cutover planned for Friday night.")
        lap.brief = lap.briefData?.plainText
        lap.pieces = ["We plan to copy the database Friday night and switch Monday.", "Pat, can you put the cutover on the CAB agenda?", "I will ask them for a date by Wednesday."]
        lap.said = ["Ravi S.", "Voice 2", "You"]
        a.voices = [MeetingVoice(label: "You", seconds: 540), MeetingVoice(label: "Ravi S.", seconds: 840, known: true), MeetingVoice(label: "Voice 2", seconds: 360)]
        a.laps = [lap]

        var b = Meeting.new(startedAt: Date().addingTimeInterval(-2 * day))
        b.title = "CAB weekly"
        b.endedAt = b.startedAt.addingTimeInterval(30 * 60)
        b.summary = "- The database cutover needs CAB approval first\n- Next CAB is Thursday"
        b.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["ORION"])

        var c = Meeting.new(startedAt: Date().addingTimeInterval(-1 * day))
        c.title = "BEACON standup"
        c.endedAt = c.startedAt.addingTimeInterval(15 * 60)
        c.summary = "- Search results are slow on large document sets\n- Vendor demo moved to January"
        c.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["BEACON"])
        return [a, b, c]
    }

    /// Sample bookmarks for the slide-back list.
    static func bookmarks(_ m: Meeting) -> [Bookmark] {
        let s = m.startedAt
        return [Bookmark(at: s.addingTimeInterval(9 * 60), lap: 2, piece: 0, words: "okay, switching to the sign-in problem…", topic: "Test sign-in"),
                Bookmark(at: s.addingTimeInterval(19 * 60), lap: 3, piece: 0, words: "Pat, can you check with CAB…", topic: "CAB"),
                Bookmark(at: s.addingTimeInterval(23 * 60), lap: 3, piece: 1, words: "so for sprint scope we drop…", topic: nil)]
    }

    /// The meeting being recorded in the demo: two briefs and one question asked.
    static func liveMeeting() -> Meeting {
        if screen.hasPrefix("p-") { return pictureLive() }
        let start = Date().addingTimeInterval(-25 * 60)
        var m = Meeting.new(startedAt: start)
        m.title = "Sprint planning · ORION"
        var l1 = Lap(id: UUID(), number: 1, startedAt: start, endedAt: start.addingTimeInterval(8 * 60),
                     transcript: "The copy test failed last night, so Friday might not work.")
        l1.briefData = brief("The overnight copy of the database to the new server failed its test run, so the Friday cutover is at risk.",
                             stands: "Open. No new date yet.",
                             value: ["Ask what failed and when it can be rerun.", "Ask whether Friday still holds.",
                                     "Offer to tell the CAB if the date moves."],
                             topics: ["Database cutover"], questions: ["What failed in the copy test?"],
                             terms: [("Copy test", "a practice run of moving the data")],
                             headline: "The copy test failed; Friday is at risk.")
        var l2 = Lap(id: UUID(), number: 2, startedAt: l1.endedAt, endedAt: start.addingTimeInterval(16 * 60),
                     transcript: "Sign-in to the test environment keeps looping and the build server is slow.")
        l2.briefData = brief("Single sign-on (SSO) to the test environment is failing: the login page loops back instead of letting people in, so testing is stalled. Separately, a slow build server may be short on memory or disk space.",
                             stands: "Open. Only troubleshooting tips so far; no decisions yet.",
                             value: ["Ask whether the sign-in loop affects everyone, and who would report it.",
                                     "Note the slow build server; ask if it slows the team.",
                                     "Offer to chase the access request if testing stays blocked."],
                             topics: ["Test sign-in", "Build server"],
                             questions: ["Should the sign-in problem go to IT?", "Is the build server slow for everyone?"],
                             terms: [("SSO", "single sign-on, one login for every work app"),
                                     ("RAM", "short-term memory a computer uses to run programs"),
                                     ("Test environment", "a copy of the app for trying changes safely")],
                             headline: "Test sign-in loop and a slow build server.")
        m.laps = [l1, l2]
        guard screen == "answer" else { return m }
        var ask = LiveAsk(id: UUID(), askedAt: start.addingTimeInterval(20 * 60), question: "Is the cutover still Friday?",
                          answer: nil, error: nil, pastTitles: ["Sprint review · ORION", "CAB weekly"])
        ask.answer = brief("Probably not. At the start Ravi said the copy test failed, and the Dec 20 CAB said a move needs approval by Thursday.",
                           stands: "", value: ["Ask: \"Do we want CAB this week, or plan for next Friday?\"",
                                               "Offer to put it on Thursday's CAB agenda."],
                           topics: ["Database cutover", "CAB"], questions: [],
                           headline: "Friday is unlikely.", backTo: "Database cutover")
        m.liveAsks = [ask]
        return m
    }

    /// The approved Brief me picture's meeting: 12 minutes in, on the third brief. "p-away": the user missed a stretch. "p-asked": someone asked them for something.
    /// The same each time it's asked, so the page finds its meeting again.
    static let noteStart = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded() * 60 + 300)
    static let agenda: [MeetingItem] = {
        return [MeetingItem(number: "CR-12", title: "Move the Orion database"), MeetingItem(number: "CR-14", title: "New sign-in page"),
         MeetingItem(number: "CR-15", title: "Retire the old file share"), MeetingItem(number: "CR-17", title: "Add a second node")]
    }()

    /// Note this (0.53): a change board on its first item, a standup, or a change board that's over.
    static func noteLive() -> Meeting {
        let over = screen == "p-note-after", up = screen == "p-note-standup"
        let start = Date().addingTimeInterval(over ? -62 * 60 : up ? -6 * 60 : -14 * 60)
        var m = Meeting.new(startedAt: start)
        m.title = up ? "Daily standup" : "Change board"
        m.attendees = ["Ravi Shah", "Dana Reyes"]
        let b = up ? brief("The copy test is ready to run again once one person gets access.", stands: "Kim is waiting on Ravi.", value: ["Ravi, can you give Kim access today?"], topics: [], questions: [], terms: [], headline: "Kim needs access")
            : brief("Moving the Orion database means every site signs out for one night. The board has to agree on the night, and on what happens if it goes wrong.", stands: "Security wants a clean scan before they say yes.",
                    value: ["What would make you stop and go back?"], topics: [], questions: [], terms: [], headline: "Security wants a scan")
        func lap(_ n: Int, _ a: Double, _ z: Double, _ words: [String], _ b: BriefData?) -> Lap {
            var l = Lap(id: UUID(), number: n, startedAt: start.addingTimeInterval(a * 60), endedAt: start.addingTimeInterval(z * 60), transcript: words.joined(separator: " "))
            l.pieces = words; l.briefData = b
            return l
        }
        func talk(_ a: Double, _ z: Double?, _ p: Int) -> [MeetingItem.Talk] { [.init(from: start.addingTimeInterval(a * 60), lap: 1, piece: p, to: z.map { start.addingTimeInterval($0 * 60) }, toLap: z == nil ? nil : 1, toPiece: z == nil ? nil : p + 1)] }
        m.laps = [lap(1, 0, up ? 2 : 4, ["First is CR 12, moving the Orion database.", "We're fine with it once the scan comes back clean.", "The new sign-in page can wait."], brief("One night signed out.", stands: "", value: [], topics: [], questions: [], terms: [], headline: "One night signed out")),
                  lap(2, up ? 2 : 4, up ? 5 : 9, ["Dana will send the scan results by January 6."], b)]
        if up {
            var i = MeetingItem(number: "ORN-41", title: "Rerun the copy test", talked: talk(2, nil, 0))
            i.note = ItemNote(decision: "Moving, with one thing in the way", lines: ["Done: the test script is fixed", "Blocked: Kim needs read access from Ravi", "Next: rerun it tomorrow"])
            m.items = [i, MeetingItem(number: "ORN-43", title: "Load test the new server")]
            return m
        }
        var list = agenda
        list[0].talked = talk(1, over ? 14 : nil, 0)
        if screen != "p-note" {
            list[0].note = ItemNote(decision: "Approved, with one condition", lines: ["Condition: Security confirms a clean scan first", "Dana sends the scan results by Jan 6", "If it goes wrong, they go back to the old database"],
                                    missing: over ? nil : "Who tells the sites, and when?", heard: "We're fine with it once the scan comes back clean.", who: "Security", kept: over ? true : nil)
        }
        if over {
            list[1].talked = talk(14, 31, 2); list[1].note = ItemNote(decision: "Held until next time", lines: ["Security has not reviewed it yet"], kept: true)
            list[2].talked = talk(31, 40, 1); list[2].note = ItemNote(decision: "Approved", lines: ["The share closes Jan 30"], kept: true)
            list[3].talked = talk(40, 46, 1)
        }
        m.items = list
        return m
    }

    static func pictureLive() -> Meeting {
        if screen.hasPrefix("p-note") { return noteLive() }
        let start = Date().addingTimeInterval(-12 * 60)
        var m = Meeting.new(startedAt: start)
        m.title = "Orion sync"
        m.project = "Orion"
        m.attendees = ["Ravi Shah", "Priya Shah", "Marcus Lee"]
        func lap(_ n: Int, _ from: Double, _ to: Double, _ b: BriefData, _ notes: [String]? = nil) -> Lap {
            var l = Lap(id: UUID(), number: n, startedAt: start.addingTimeInterval(from * 60), endedAt: start.addingTimeInterval(to * 60), transcript: b.headline)
            l.briefData = b
            l.notes = notes
            return l
        }
        let short = { (h: String) in brief(h + ".", stands: "", value: [], topics: [], questions: [], terms: [], headline: h) }
        var last = brief("A cutover is the night everyone moves from the old database to the new one. First they copy all the data and check that every record arrived. If that copy test fails, moving would lose records, so the date waits for a clean copy.",
                         stands: "The copy test failed last night. They want January 16 instead of January 9.",
                         value: ["Does January 16 work for security?", "What has to be true before we try the copy again?"], topics: ["Cutover"], questions: [],
                         terms: [("Rollback", "going back to the old database if the night goes wrong."), ("Downtime", "how long nobody can log in.")], headline: "Copy test failed")
        if screen == "p-away" { last.away = "Legal still has the contract." }
        if screen == "p-asked" { last.askedOfYou = "Ravi asked if you can get security to agree to the new date by Friday." }
        m.laps = [lap(1, 0, 3, short("Downtime is fine")), lap(2, 3, 6, short("Legal is waiting"), ["Ravi prefers nights"]), lap(3, 6, 11, last)]
        if screen.hasPrefix("p-guess") || screen == "p-voices" {
            // A new voice, and what the others call it (0.58).
            m.attendees = ["Ravi Shah", "Priya Patel", "Marcus Lee", "Kim Park", "Dana Reyes"]
            let either = screen == "p-guess-either"
            m.laps[2].pieces = ["Hi, this is Ravi.", "Priya, where are we on access?", "The access request went in on Monday. I haven\u{2019}t heard back.", "Okay. I\u{2019}ll look for it today.",
                                "I can ask them again this afternoon if nothing comes.", either ? "Thanks, Kim. That\u{2019}s what we needed." : "Thanks, Priya. That\u{2019}s what we needed.", "Friday works for training."]
            if screen == "p-guess-past" { m.laps[2].pieces?[2] = "I sent the access request on Monday."; m.laps[2].pieces?[5] = "That\u{2019}s what we needed." }
            m.laps[2].said = ["Ravi Shah", "Marcus Lee", "Voice 1", "Marcus Lee", "Voice 1", "Ravi Shah", "Voice 2"]
            m.voices = [MeetingVoice(label: "Voice 1", seconds: 480), MeetingVoice(label: "Voice 2", seconds: 120), MeetingVoice(label: "Marcus Lee", seconds: 660, known: true), MeetingVoice(label: "Ravi Shah", seconds: 360)]
        }
        return m
    }
}
