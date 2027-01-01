import Foundation

// One conversation (0.75, drawing 84, approved 2026-12-31): the same one on every page and device, each part marked with what it was about and where it was said.
// It's kept a day at a time, as Today's already was, so nothing about how conversations are saved had to change; the days are shown as one.

extension Discussion.Turn {
    /// What it was about, for showing only that. Nil: nothing in particular.
    func subject(in scope: String) -> OneTalk.Subject? {
        // One thing has a conversation of its own (0.83).
        if let k = aboutKey, OneTalk.Subject.thing(k) != nil { return .init(key: k, title: aboutTitle ?? "") }
        for s in [aboutScope ?? "", scope] {
            if case .project(let p) = DiscussionScope(raw: s) { return .init(key: "project:" + MeetingLibrary.key(p), title: p) }
        }
        if let t = aboutTitle, !t.isEmpty { return .init(key: aboutKey ?? "title:" + t.lowercased(), title: t) }
        return nil
    }
}

enum OneTalk {
    struct Subject: Equatable, Hashable { var key: String; var title: String }

    /// One question with its answer, from any day.
    struct Part: Identifiable, Equatable {
        var turn: Discussion.Turn
        var from: UUID
        var subject: Subject?
        /// From one of the days, or about one action. Not: an older conversation, shown only with its own subject.
        var always = true
        var id: UUID { turn.id }
        /// Kept under the one thing that was on top of Today when it was said.
        var onTop: Bool { turn.aboutKey.map { k in !["project:", "page:", "title:", "meeting:", "all", "action:", "line:", "jira:"].contains { k.hasPrefix($0) } } ?? false }
    }

    /// Which conversations are part of it: each day's, and the ones about a single action. The rest, from before, stay in Everything you asked and join when
    /// only their project is shown.
    static func parts(_ all: [Discussion], today: Discussion, now: Date = Date(), days: Int = 60) -> [Part] {
        let start = Calendar.current.startOfDay(for: now)
        let daily = Set((0..<days).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: start) }.map { TodayThread.shared(TodayLog.day($0)) })
        return (all.filter { $0.id != today.id } + [today]).flatMap { d in
            let always = d.id == today.id || d.actionID != nil || daily.contains(d.id)
            return d.turns.map { Part(turn: $0, from: d.id, subject: $0.subject(in: d.scope), always: always) }
        }
        .filter { $0.always || $0.subject != nil }
        .sorted { ($0.turn.askedAt, $0.id.uuidString) < ($1.turn.askedAt, $1.id.uuidString) }
    }

    /// What's shown: everything, or one subject.
    static func shown(_ parts: [Part], only: String?, projects: [String] = []) -> [Part] {
        guard let only else { return parts.filter(\.always) }
        return parts.filter { p in
            // Said on Today while this very thing was on top.
            if let k = p.turn.aboutKey, k.hasPrefix("m-"), Subject.fromToday(k) == only { return true }
            // Said on Today under the thing on top: that it was about that is only a guess, so a project's page shows it once the words, or what changed, say so (0.82).
            if p.onTop, only.hasPrefix("project:"), (p.turn.changes ?? []).isEmpty { return Self.also(p.turn, projects).map { "project:" + MeetingLibrary.key($0) } == only }
            // Said about one thing on this project: the project's page has it too.
            if only.hasPrefix("project:"), p.subject?.thing != nil, case .project(let n) = DiscussionScope(raw: p.turn.aboutScope ?? "all") { return "project:" + MeetingLibrary.key(n) == only }
            return p.subject?.key == only || only.hasPrefix("project:") && p.subject.map { !$0.key.hasPrefix("project:") } ?? true && p.always && Self.also(p.turn, projects).map { "project:" + MeetingLibrary.key($0) } == only
        }
    }

    /// The one project something asked elsewhere is really about (0.82): named in the question, or else in how the answer starts. Two or more, or none: nil.
    static func also(_ t: Discussion.Turn, _ projects: [String]) -> String? {
        func named(_ text: String) -> [String] {
            let words = " " + text.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
            return projects.filter { p in
                let n = p.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ")
                return n.count > 1 && words.contains(" " + n + " ")
            }
        }
        let asked = named(t.question)
        if !asked.isEmpty { return asked.count == 1 ? asked[0] : nil }
        let start = t.answer.map { String($0.prefix { !".!?\n".contains($0) }) } ?? "", said = named(start)
        return said.count == 1 ? said[0] : nil
    }

    /// The names at the top: what was talked about lately, newest first, with the page's own first.
    static func subjects(_ parts: [Part], here: Subject?, most: Int = 5) -> [Subject] {
        var out: [Subject] = []
        for s in parts.reversed().filter(\.always).compactMap(\.subject) where !out.contains(where: { $0.key == s.key }) { out.append(s) }
        if let here, parts.contains(where: { $0.subject?.key == here.key }) {
            out.removeAll { $0.key == here.key }
            out.insert(here, at: 0)
        }
        return Array(out.prefix(most))
    }

    /// Said over a part when it's about something else, or was said elsewhere or on another day, than the one before.
    static func mark(_ p: Part, after q: Part?, on device: String, now: Date = Date(), calendar: Calendar = .current) -> String? {
        let day = !(q.map { calendar.isDate($0.turn.askedAt, inSameDayAs: p.turn.askedAt) } ?? calendar.isDate(p.turn.askedAt, inSameDayAs: now))
        guard q == nil || day || q?.subject != p.subject || q?.turn.device != p.turn.device else { return nil }
        var said: [String] = []
        if let s = p.subject { said.append(s.title.uppercased()) }
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(p.turn.askedAt, inSameDayAs: now) ? "h:mm" : "MMM d, h:mm"
        let at = f.string(from: p.turn.askedAt)
        if let d = p.turn.device, d != device { said.append("FROM YOUR \(d.uppercased()), \(at.uppercased())") } else { said.append(at.uppercased()) }
        return said.joined(separator: ". ")
    }
}
