import Foundation

/// Who usually handles a topic, worked out on the device from what meetings recorded (0.10): who owned actions and risks
/// on it, and who was speaking when it came up. Being invited never counts on its own. The user's answer beats the pattern.
struct TopicBook {
    struct Handler: Equatable, Identifiable {
        var name: String
        /// Actions and risks on the topic they owned.
        var owned = 0
        /// Briefs on the topic where they were tagged as speaking.
        var spoke = 0
        /// Meetings on the topic they were in.
        var present = 0
        /// The user's own answer, when they gave one.
        var confirmed: Bool?
        var id: String { name.lowercased() }

        /// Enough to call a pattern, without the user's word.
        var isPattern: Bool { owned >= 2 || spoke >= 2 || (owned >= 1 && spoke >= 1) }
        var handles: Bool { confirmed ?? isPattern }
        fileprivate var weight: Int { (confirmed == true ? 1000 : 0) + owned * 3 + spoke * 2 }

        func why(of meetings: Int) -> String {
            var parts: [String] = []
            if owned > 0 { parts.append("owned \(owned) \(owned == 1 ? "item" : "items") on this") }
            if spoke > 0 { parts.append("spoke on it \(spoke == 1 ? "once" : "\(spoke) times")") }
            if present > 0 { parts.append("in \(min(present, meetings)) of \(meetings) \(meetings == 1 ? "meeting" : "meetings")") }
            let line = parts.isEmpty ? "you said so" : parts.joined(separator: ", ")
            return line.prefix(1).uppercased() + line.dropFirst()
        }
    }

    struct Topic: Identifiable, Equatable {
        var name: String
        var meetings: [UUID]
        var since: Date?
        var people: [Handler]
        var id: String { TopicBook.key(name) }
        var handlers: [Handler] { people.filter(\.handles) }
        /// In at least half of three or more meetings on it, with nothing that says they handle it.
        var onlyThere: [Handler] { people.filter { !$0.handles && $0.confirmed == nil && meetings.count >= 3 && $0.present * 2 >= meetings.count } }
    }

    let topics: [Topic]

    /// "Cyber security", "cybersecurity" and "Cyber-Security" are one topic.
    static func key(_ s: String) -> String {
        let k = String(s.lowercased().filter { $0.isLetter || $0.isNumber })
        return k.count > 4 && k.hasSuffix("s") && !k.hasSuffix("ss") ? String(k.dropLast()) : k
    }

    /// Whether words name a topic, as whole words, however it's spaced.
    static func names(_ topic: String, in text: String) -> Bool { Words(text).name(key(topic)) }

    /// A text cut into words once, to look for many topics in it.
    struct Words {
        private let runs: Set<String>
        init(_ text: String) {
            let w = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            var runs = Set<String>()
            for i in w.indices {
                var joined = ""
                for j in i..<min(i + 5, w.count) { joined += w[j]; runs.insert(TopicBook.key(joined)) }
            }
            self.runs = runs
        }
        func name(_ key: String) -> Bool { key.count > 2 && runs.contains(key) }
    }

    init(meetings: [Meeting], projects: [ProjectStatus] = [], knowHow: KnowHow = KnowHow(), people: [Person] = [], me: String = "") {
        struct Found { var name: String; var meetings: [UUID] = []; var since: Date?; var people: [String: Handler] = [:] }
        var found: [String: Found] = [:]
        let reader = KnowHow.plain(me)
        /// The person behind a name, or nil for the user, a role or nobody.
        func person(_ raw: String?) -> String? {
            guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
            let known = MeetingFocus.matchPerson(raw, people: people)?.name
            let plain = KnowHow.plain(known ?? raw)
            guard !plain.isEmpty, !["you", "unknown", "none", "team", "everyone", "other speaker"].contains(plain), plain != reader,
                  reader.isEmpty || plain != reader.split(separator: " ").first.map(String.init) else { return nil }
            if let known { return known }
            return raw.contains(",") ? plain.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") : raw
        }
        func add(_ key: String, _ name: String, _ change: (inout Handler) -> Void) {
            var h = found[key]?.people[name.lowercased()] ?? Handler(name: name)
            change(&h)
            found[key]?.people[name.lowercased()] = h
        }

        let kept = meetings.filter { !$0.isDeleted }.sorted { $0.startedAt < $1.startedAt }
        for n in knowHow.notes where n.scope == .topic {
            if let t = n.about, found[Self.key(t)] == nil { found[Self.key(t)] = Found(name: t) }
        }
        for p in knowHow.people where found[Self.key(p.topic)] == nil { found[Self.key(p.topic)] = Found(name: p.topic) }
        for m in kept {
            for t in MeetingTopics.topicsSoFar(m) {
                let k = Self.key(t)
                guard k.count > 2 else { continue }
                if found[k] == nil { found[k] = Found(name: t) }
                if found[k]?.meetings.last != m.id { found[k]?.meetings.append(m.id) }
                if found[k]?.since == nil { found[k]?.since = m.startedAt }
            }
        }
        let keys = Array(found.keys)
        for m in kept {
            let topicsHere = Set(MeetingTopics.topicsSoFar(m).map(Self.key))
            for a in m.actions ?? [] where !a.isDismissed && !a.isMaybe {
                guard let who = person(a.owner) else { continue }
                let words = Words(a.text)
                for k in keys where words.name(k) { add(k, who) { $0.owned += 1 } }
            }
            for lap in m.laps {
                let on = Set((lap.briefData?.topics ?? []).map(Self.key))
                for who in Set((lap.speakers ?? []).compactMap { person($0) }) { for k in on where found[k] != nil { add(k, who) { $0.spoke += 1 } } }
            }
            let here = Set((m.attendees ?? []).compactMap { person($0) } + m.laps.flatMap { $0.speakers ?? [] }.compactMap { person($0) })
            for k in topicsHere where found[k] != nil { for who in here { add(k, who) { $0.present += 1 } } }
        }
        for page in projects {
            for r in page.items where r.kind == .risk {
                guard let who = person(r.roamOwner) else { continue }
                let words = Words(r.text)
                for k in keys where words.name(k) { add(k, who) { $0.owned += 1 } }
            }
        }
        for p in knowHow.people { add(Self.key(p.topic), p.name) { $0.confirmed = p.handles } }

        let asked = Set(knowHow.notes.filter { $0.scope == .topic }.compactMap { $0.about.map(Self.key) } + knowHow.people.map { Self.key($0.topic) })
        topics = found.filter { $0.value.meetings.count >= 2 || asked.contains($0.key) }
            .map { _, f in
                Topic(name: f.name, meetings: f.meetings, since: f.since,
                      people: f.people.values.sorted { ($0.weight, $0.present, $1.name) > ($1.weight, $1.present, $0.name) })
            }
            .sorted { $0.meetings.count != $1.meetings.count ? $0.meetings.count > $1.meetings.count : $0.name < $1.name }
    }

    func topic(_ name: String) -> Topic? { topics.first { $0.id == Self.key(name) } }

    /// Topics some words are about: the longest name first, since it's the most particular.
    func about(_ text: String) -> [Topic] {
        let w = Words(text)
        return topics.filter { w.name($0.id) }.sorted { $0.id.count != $1.id.count ? $0.id.count > $1.id.count : $0.name < $1.name }
    }

    /// Who to ask about some words: the first topic they name that someone handles, and up to three of them.
    func whoHandles(_ text: String) -> (topic: Topic, people: [Handler])? {
        guard let t = about(text).first(where: { !$0.handlers.isEmpty }) else { return nil }
        return (t, Array(t.handlers.prefix(3)))
    }
}

/// What an Inbox item most likely needs next (0.10). Worked out from its words on the device.
enum NextStep {
    /// Whether an action is about getting people together.
    static func needsMeeting(_ text: String) -> Bool {
        let w = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        let all = Set(w)
        let t = " " + w.joined(separator: " ") + " "
        if t.contains(" meet with ") || t.contains(" sit down with ") || t.contains(" sync with ") { return true }
        if let g = w.firstIndex(of: "get"), w[g...].prefix(8).contains("together") { return true }
        let arrange: Set = ["schedule", "arrange", "organize", "organise", "book", "convene", "hold", "plan", "set"]
        let gathering: Set = ["meeting", "call", "session", "sync", "workshop", "walkthrough", "huddle", "working", "discussion", "demo", "time"]
        guard let verb = w.first(where: arrange.contains) else { return false }
        if verb == "set", !t.contains(" set up ") { return false }
        // "Set up the demo environment" is work, not a meeting.
        return !all.isDisjoint(with: gathering.subtracting(["working", "demo"]))
            || t.contains(" working session ") || t.contains(" demo with ")
    }

    /// "Marcus", "Marcus and Owen", "Marcus, Owen and Dana".
    static func names(_ people: [TopicBook.Handler]) -> String {
        let n = people.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        guard n.count > 1, let last = n.last else { return n.first ?? "" }
        return n.dropLast().joined(separator: ", ") + " and " + last
    }

    static func usually(_ people: [TopicBook.Handler], _ topic: String) -> String {
        "\(names(people)) usually \(people.count == 1 ? "handles" : "handle") \(topic)"
    }
}

/// An action the user already handed off by email from Jonas and that isn't done yet (0.10). Read from the drafts kept
/// with its chat; nothing new is stored.
struct Handoff: Identifiable, Equatable {
    var item: ActionItem
    var meetingID: UUID
    var draft: MailDraft
    var id: UUID { item.id }
    var at: Date { draft.openedAt ?? .distantPast }

    /// Mail said it went (or, on a Mac, that it opened).
    static func went(_ d: MailDraft) -> Bool {
        d.openedAt != nil && (d.outcome == "Sent" || d.outcome == "Opened in Mail")
    }

    static func all(_ discussions: [Discussion], meetings: [Meeting], now: Date = Date(), days: Double = 45) -> [Handoff] {
        var out: [Handoff] = []
        for d in discussions {
            guard let aid = d.actionID, let draft = d.turns.last(where: { $0.draft.map(went) == true })?.draft,
                  let at = draft.openedAt, now.timeIntervalSince(at) < days * 86_400,
                  let m = meetings.first(where: { m in !m.isDeleted && (m.actions ?? []).contains { $0.id == aid } }),
                  let item = m.actions?.first(where: { $0.id == aid }), !item.done, !item.isDismissed,
                  !out.contains(where: { $0.id == aid }) else { continue }
            out.append(Handoff(item: item, meetingID: m.id, draft: draft))
        }
        return out.sorted { $0.at > $1.at }
    }

    var words: String {
        let day = at.formatted(.dateTime.month(.abbreviated).day())
        guard draft.kind == .email else {
            return "Details emailed to you \(day). It's marked done when the meeting shows up on your calendar."
        }
        return draft.to.isEmpty ? "You sent an email about this \(day)." : "You emailed \(draft.to.joined(separator: ", ")) \(day)."
    }
}
