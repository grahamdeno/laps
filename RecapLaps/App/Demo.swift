import Foundation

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
        let soon = UserDefaults.standard.bool(forKey: "demoSoon") || screen == "brief"
        return [UpcomingMeeting(title: "Sprint review · ORION", start: now.addingTimeInterval(soon ? 25 * 60 : 3 * 3600), end: nil, people: 3,
                                attendees: ["Ravi S.", "Priya Shah", "Marcus Lee"])]
    }

    static func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("RecapLapsDemo", isDirectory: true)
    }

    /// A fresh store with sample meetings. Each launch starts clean.
    @MainActor
    static func store() -> MeetingStore {
        let dir = directory()
        try? FileManager.default.removeItem(at: dir)
        let store = MeetingStore(directory: dir)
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
        if ["tracks", "productarea", "who", "team"].contains(screen) { seedAreas(store) }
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
}
