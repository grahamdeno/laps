import Foundation
import UserNotifications

/// Reads old meetings into their projects (0.30), only when the user picks which: each one's summary is written again with the app's own rules, then its
/// project's page takes in what it says, oldest first. An old action never lands on a list, and old changes don't wait to be confirmed.
@MainActor
final class OldMeetingReader: ObservableObject {
    static let shared = OldMeetingReader()
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    @Published private(set) var problem: String?
    private var task: Task<Void, Never>?
    /// What the last run came to, kept until the user has seen it (0.62.1): it used to stop showing without a word.
    struct Finished: Codable, Equatable { var read: Int; var projects: [String]; var decisions: Int }
    @Published private(set) var finished: Finished? = Demo.isOn ? nil : UserDefaults.standard.data(forKey: "oldRead").flatMap { try? JSONDecoder().decode(Finished.self, from: $0) }
    func seen() { finished = nil; UserDefaults.standard.removeObject(forKey: "oldRead") }
    var isReading: Bool { task != nil }

    /// What an old action is marked with: it stays with its meeting, off every list.
    static let past = "past"

    func read(_ ids: [UUID], store: MeetingStore) {
        guard task == nil, !ids.isEmpty else { return }
        problem = nil
        total = ids.count
        done = 0
        seen()
        task = Task {
            var read: [UUID] = []
            for id in ids.compactMap({ store.meeting($0) }).sorted(by: { $0.startedAt < $1.startedAt }).map(\.id) {
                guard !Task.isCancelled else { break }
                if let trouble = await one(id, store: store) { problem = trouble; break }
                done += 1
                read.append(id)
            }
            task = nil
            if !read.isEmpty { finish(read, store: store) }
        }
    }

    private func finish(_ ids: [UUID], store: MeetingStore) {
        let list = ids.compactMap { store.meeting($0) }
        var names: [String] = []
        for p in list.compactMap(\.project) where !names.contains(p) { names.append(p) }
        let f = Finished(read: ids.count, projects: names, decisions: list.reduce(0) { $0 + ($1.record?.decisions.count ?? 0) })
        finished = f
        UserDefaults.standard.set(try? JSONEncoder().encode(f), forKey: "oldRead")
        TubeDrums.play(.done)
        Platform.announce(Self.words(f))
        // Seen only when Jonas isn't in front; nothing if notices are off.
        let c = UNMutableNotificationContent()
        c.title = problem == nil ? "Your old meetings are read" : "Some old meetings are read"
        c.body = Self.words(f)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "oldRead", content: c, trigger: nil))
    }

    static func words(_ f: Finished) -> String {
        (f.read == 1 ? "1 meeting is read" : "\(f.read) meetings are read") + (f.projects.isEmpty ? "" : " into \(NextStep.list(f.projects))") + (f.decisions == 0 ? "." : f.decisions == 1 ? ", with 1 decision." : ", with \(f.decisions) decisions.")
    }

    func stop() { task?.cancel(); task = nil }

    private func one(_ id: UUID, store: MeetingStore) async -> String? {
        guard let m = store.meeting(id), !m.isDeleted, m.record == nil else { return nil }
        if let trouble = await Summarizer.summarize(meetingID: id, store: store, foldStatus: false, quietly: true) { return trouble }
        guard var now = store.meeting(id) else { return nil }
        now.actions = now.actions?.map { a in var a = a; if !a.done, a.dismissed == nil { a.dismissed = Self.past }; return a }
        store.save(now)
        let began = Date()
        await StatusUpdater.update(meetingID: id, store: store)
        store.settleOld(id, since: began)
        return nil
    }
}

extension MeetingStore {
    /// Old meetings that haven't been read into their project yet, by project.
    var unreadOld: [(project: String, ids: [UUID])] {
        let list = keptMeetings.filter { $0.cameFrom != nil && $0.record == nil && !$0.laps.isEmpty && $0.project != nil }
        return Dictionary(grouping: list, by: { $0.project! }).map { ($0.key, $0.value.map(\.id)) }.sorted { ($1.ids.count, $0.project) < ($0.ids.count, $1.project) }
    }

    /// What an old meeting put on its pages stays, as heard; it's dated when it was said and doesn't wait for an answer.
    func settleOld(_ meetingID: UUID, since: Date) {
        for p in projects where p.meetingIDs.contains(meetingID) {
            var page = p
            page.proposals.removeAll { $0.meetingID == meetingID }
            for i in page.items.indices where page.items[i].updatedAt >= since {
                if let said = page.items[i].sources.map(\.date).max(), said < since.addingTimeInterval(-86_400) { page.items[i].updatedAt = said }
            }
            if page != p { saveProject(page, touch: false) }
        }
    }

    /// The recordings whose meetings are all here, brought in before.
    func haveAlready(_ plans: [OldPlan]) -> Set<String> {
        let ids = Set(meetings.map(\.id))
        return Set(plans.filter { p in let all = p.parts.filter(\.on).map { OldPlan.meetingID(p.recording.id, $0.from) }; return !all.isEmpty && all.allSatisfy(ids.contains) }.map(\.id))
    }

    /// Adds the meetings; one Undo takes them all out again.
    func bringIn(_ plans: [OldPlan], from source: String) -> [UUID] {
        let names = products.map { (project: $0.name, also: $0.aliases) }, me = AppSettings.userName
        let made = plans.filter(\.on).flatMap { $0.meetings(from: source, me: me) }.map { m -> Meeting in
            var m = m
            m.project = OldMeetings.project(m, names: names)
            return m
        }
        let ids = saveNew(made)
        if !ids.isEmpty {
            UndoCenter.shared.record("Brought in \(ids.count) meetings") { [weak self] in for id in ids { self?.softDelete(id) } }
        }
        return ids
    }
}
