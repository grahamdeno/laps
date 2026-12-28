import XCTest
@testable import RecapLaps

/// How long everyday work takes with a few months of meetings. Speed branch only, never merged. Everything is made up.
@MainActor
final class SpeedTests: XCTestCase {
    func testSpeed() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let words = ["copy", "test", "cutover", "vendor", "login", "date", "team", "moves", "Friday", "review", "data", "rollback", "Dana", "Ravi", "Orion", "waits", "for", "the", "next", "check"]
        let names = (0..<10).map { "Project \(["Oak", "Elm", "Fir", "Ash", "Bay", "Yew", "Box", "Ivy", "Fig", "Rye"][$0])" }
        let people = (0..<40).map { "Person\($0) Smith\($0)" }
        var n = 7
        func rnd(_ m: Int) -> Int { n = (n &* 1103515245 &+ 12345) & 0x7fffffff; return n % m }
        func say(_ c: Int) -> String { (0..<c).map { _ in words[rnd(words.count)] }.joined(separator: " ") }
        let store = MeetingStore(directory: dir)
        store.setPeople(people.map { Person(name: $0, role: "Engineer") })
        store.saveOrg(OrgDraft(areas: ["Database", "Security", "Testing", "Training"].enumerated().map { i, a in FunctionalArea(name: a, lead: people[i], members: Array(people[(4 + i * 6)..<(10 + i * 6)])) }))
        var all: [Meeting] = []
        for i in 0..<120 {
            var m = Meeting(title: "Meeting \(i % 15)", startedAt: Date().addingTimeInterval(-Double(i) * 43_000))
            m.endedAt = m.startedAt.addingTimeInterval(1800)
            m.laps = (0..<10).map { l in
                let pieces = (0..<25).map { _ in say(18) }
                return Lap(id: UUID(), number: l + 1, startedAt: m.startedAt.addingTimeInterval(Double(l) * 180), endedAt: m.startedAt.addingTimeInterval(Double(l + 1) * 180), transcript: pieces.joined(separator: " "), brief: say(60), pieces: pieces, said: pieces.map { _ in people[rnd(40)] })
            }
            m.summary = "SUMMARY\n" + say(150) + "\nPROJECTS\n" + names[i % 10] + ", " + names[(i + 3) % 10]
            m.record = MeetingRecord(decisions: [say(9)], openQuestions: [say(8)], risks: [say(8)], projects: [names[i % 10], names[(i + 3) % 10]])
            m.actions = (0..<7).map { _ in ActionItem(id: UUID(), text: say(9), done: rnd(3) == 0, owner: people[rnd(40)], due: "Friday", mine: rnd(4) == 0) }
            all.append(m)
        }
        _ = store.saveNew(all)
        for (j, name) in names.enumerated() {
            let kinds: [ProjectStatus.Kind] = [.milestone, .risk, .decision, .ask]
            var c: [StatusBook.Update.Change] = []
            for k in 0..<30 { c.append(.init(action: .add, ref: nil, kind: kinds[k % 4], text: say(8) + (k % 4 == 0 ? "; Jan \(k % 27 + 1)" : ""), heard: say(10))) }
            store.saveProject(StatusBook.apply(StatusBook.Update(level: .atRisk, note: say(10), changes: c, gaps: (0..<6).map { _ in say(8) + "?" }), to: ProjectStatus(name: name, updatedAt: Date()), meetingID: all[j].id, meetingTitle: all[j].title, date: all[j].startedAt))
        }
        func time(_ what: String, _ times: Int = 5, _ f: () -> Void) {
            var t: [Double] = []
            for _ in 0..<times { let s = DispatchTime.now().uptimeNanoseconds; f(); t.append(Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6) }
            print(String(format: "SPEED|%@|first %.1f ms|typical %.1f ms", what, t[0], t.sorted()[times / 2]))
        }
        let a = all[0].actions![0]
        // Each part worked out right after a change, when nothing is kept yet.
        func fresh(_ what: String, _ f: () -> Void) {
            var t: [Double] = []
            for _ in 0..<3 {
                store.updateAction(meetingID: all[0].id, actionID: a.id, label: "x", offer: false) { $0.done.toggle() }
                let s = DispatchTime.now().uptimeNanoseconds; f(); t.append(Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6)
            }
            print(String(format: "SPEED|fresh %@|first %.1f ms|typical %.1f ms", what, t[0], t.sorted()[1]))
        }
        fresh("todayStack") { _ = store.todayStack(now: Date(), hasKey: true, triage: 0) }
        fresh("todayTopics") { _ = store.todayTopics(now: Date(), left: []) }
        fresh("ranked") { _ = RankedActions(store: store, mineOnly: false) }
        fresh("inbox") { _ = store.inbox }
        fresh("jiraNudges") { _ = store.jiraNudges }
        fresh("handoffs") { _ = store.handoffs }
        fresh("settle") { _ = store.settleSteps(.all) }
        fresh("checks") { _ = store.checksToday }
        fresh("newNames") { _ = store.newProjectNames }
        fresh("risksToOwn") { _ = store.risksToOwn }
        fresh("invites") { _ = InviteCheck.today(store) }
        fresh("differ") { _ = store.notesThatDiffer }
        fresh("kept") { _ = store.keptMeetings }
        fresh("products") { _ = store.products }
        fresh("lines") { for n in names { _ = store.line(for: n) } }
        fresh("one line") { _ = store.line(for: names[0]) }
        fresh("work of one") { _ = store.work(for: names[0]) }
        fresh("myWork") { _ = store.myWork() }
        fresh("everyone") { _ = store.everyone }
        fresh("wanted") { _ = store.wanted() }
        fresh("find") { _ = store.find("cutover vendor") }
    }
}
