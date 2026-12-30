import Foundation

/// An agenda given before its meeting starts (0.53): one small file for each, beside the meetings, so it's on every device of the user's and two
/// agendas never write over each other. Whichever device records takes it; the file goes a week after the meeting.
struct AgendaAhead: Codable, Equatable {
    /// The meeting's name on the calendar, and when it starts there.
    var title: String
    var start: Date
    /// Empty when the user took everything off it: that has to reach the other devices too.
    var items: [MeetingItem]
    var updatedAt: Date

    /// Same calendar event, same file, on any device.
    static func file(_ title: String, _ start: Date) -> String { "agenda-\(MeetingStore.contentHash(Data(MeetingBrief.id(title, start).utf8))).json" }
    var file: String { Self.file(title, start) }

    /// The later change wins; an item with a note or talk is never on one of these, so nothing written is lost.
    static func newer(_ a: AgendaAhead, _ b: AgendaAhead) -> AgendaAhead { b.updatedAt > a.updatedAt ? b : a }
}

extension MeetingStore {
    /// The one for a meeting by this name around `now`: recording rarely starts on the minute, and an event can move a little.
    func agendaAhead(_ title: String, near now: Date) -> AgendaAhead? {
        let k = MeetingLibrary.key(title)
        return agendas.filter { MeetingLibrary.key($0.title) == k && abs($0.start.timeIntervalSince(now)) < 3600 }.min { abs($0.start.timeIntervalSince(now)) < abs($1.start.timeIntervalSince(now)) }
    }

    /// False when it couldn't be saved.
    @discardableResult
    func setAgendaAhead(_ items: [MeetingItem], title: String, start: Date, now: Date = Date()) -> Bool {
        // The same one again when the event moved a little since.
        let was = agendaAhead(title, near: start)
        guard was != nil || !items.isEmpty else { return true }
        let a = AgendaAhead(title: was?.title ?? title, start: was?.start ?? start, items: items, updatedAt: now)
        guard writeAgenda(a) else { return false }
        agendas = agendas.filter { $0.file != a.file } + [a]
        return true
    }

    /// From the folder used before: each joins unless this one has a later version.
    func carryAgendas(_ old: [AgendaAhead]) {
        for a in old where agendas.first(where: { $0.file == a.file }).map({ $0.updatedAt < a.updatedAt }) ?? true {
            if writeAgenda(a) { agendas = agendas.filter { $0.file != a.file } + [a] }
        }
    }

    private func writeAgenda(_ a: AgendaAhead) -> Bool {
        let url = directory.appendingPathComponent(a.file)
        guard let data = try? Self.encoder.encode(a), (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return false }
        wroteFile(url, data)
        return true
    }

    /// Reads them all, takes the later of two versions iCloud kept apart, and lets go of those a week past. One that can't be read is left alone.
    func loadAgendas(_ files: [URL], now: Date = Date()) {
        var out: [AgendaAhead] = []
        for url in files where url.lastPathComponent.hasPrefix("agenda-") && url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let a = try? Self.decoder.decode(AgendaAhead.self, from: data) else { continue }
            if a.start < now.addingTimeInterval(-7 * 86_400) { try? FileManager.default.removeItem(at: url); continue }
            let (best, read) = SyncConflicts.fold(SyncConflicts.waiting(url), into: a, decode: { try? Self.decoder.decode(AgendaAhead.self, from: $0) }, merge: AgendaAhead.newer)
            if best == a || writeAgenda(best) { SyncConflicts.settle(read) }
            out.append(best)
        }
        if out != agendas { agendas = out }
    }
}
