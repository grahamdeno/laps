import Foundation

/// Topics, questions and photos gathered from a meeting's briefs. Pure functions over `Meeting`, no network.
/// From 0.4.
enum MeetingTopics {
    /// A brief with the time it covers up to.
    struct Brief { var at: Date; var data: BriefData; var label: String }

    static func briefs(_ m: Meeting) -> [Brief] {
        var out: [Brief] = []
        for lap in m.laps { if let d = lap.briefData { out.append(Brief(at: lap.endedAt, data: d, label: "Brief")) } }
        for r in m.rebriefs { if let d = r.briefData { out.append(Brief(at: r.createdAt, data: d, label: r.scopeLabel ?? "Brief")) } }
        return out.sorted { $0.at < $1.at }
    }

    /// The same question written slightly differently counts once.
    static func key(_ s: String) -> String {
        s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    static func sameTopic(_ a: String, _ b: String) -> Bool { key(a) == key(b) }

    /// Topic names in the order they first came up.
    static func topicsSoFar(_ m: Meeting) -> [String] {
        var seen: [String] = []
        for b in briefs(m) { for t in b.data.topics ?? [] where !seen.contains(where: { sameTopic($0, t) }) { seen.append(t) } }
        return seen
    }

    // MARK: My questions

    struct Question: Identifiable, Equatable {
        var text: String
        var asked: Bool
        var answeredAt: Date?
        var id: String { MeetingTopics.key(text) }
    }

    struct Group: Identifiable, Equatable {
        var topic: String
        var latest: Date
        /// When this topic came up again after something else.
        var cameBackAt: Date?
        var questions: [Question]
        var id: String { MeetingTopics.key(topic) }
    }

    static let general = "General"

    /// Every suggested question, grouped by topic, the most recent topic first. Answered ones sink to the end of
    /// their group; the caller decides whether to show them.
    static func questions(_ m: Meeting) -> [Group] {
        let all = briefs(m)
        var answeredAt: [String: Date] = [:]
        for b in all { for a in b.data.answered ?? [] where answeredAt[key(a)] == nil { answeredAt[key(a)] = b.at } }
        let asked = Set((m.askedQuestions ?? []).map(key))
        var groups: [Group] = []
        var placed = Set<String>()
        var lastTopic: String?
        for b in all {
            let topic = b.data.topics?.first ?? general
            let qs = b.data.questions ?? (b.data.worthAsking.map { [$0] } ?? [])
            var gi = groups.firstIndex { sameTopic($0.topic, topic) }
            if gi == nil {
                groups.append(Group(topic: topic, latest: b.at, cameBackAt: nil, questions: []))
                gi = groups.count - 1
            } else if let lastTopic, !sameTopic(lastTopic, topic) {
                groups[gi!].cameBackAt = b.at
            }
            groups[gi!].latest = b.at
            lastTopic = topic
            for q in qs where !placed.contains(key(q)) {
                placed.insert(key(q))
                groups[gi!].questions.append(Question(text: q, asked: asked.contains(key(q)), answeredAt: answeredAt[key(q)]))
            }
        }
        for i in groups.indices {
            groups[i].questions.sort { ($0.answeredAt == nil ? 0 : 1) < ($1.answeredAt == nil ? 0 : 1) }
        }
        return groups.filter { !$0.questions.isEmpty }.sorted { $0.latest > $1.latest }
    }

    /// Questions still open (not asked, not answered), for the next brief and the summary.
    static func openQuestions(_ m: Meeting) -> [String] {
        questions(m).flatMap(\.questions).filter { !$0.asked && $0.answeredAt == nil }.map(\.text)
    }

    /// Questions never asked or answered, for the meeting record.
    static func unasked(_ m: Meeting) -> [String] { openQuestions(m) }

    // MARK: Past meetings on the same topics

    /// Past meetings that share this meeting's topics or projects, best match first, then most recent.
    static func relatedPast(_ m: Meeting, in past: [Meeting], limit: Int = 5) -> [Meeting] {
        let names = (topicsSoFar(m) + (m.record?.projects ?? [])).map(key).filter { $0.count >= 3 }
        guard !names.isEmpty else { return [] }
        let scored: [(Meeting, Int)] = past.compactMap { p in
            guard p.id != m.id else { return nil }
            let theirs = Set((topicsSoFar(p) + (p.record?.projects ?? [])).map(key))
            let text = (p.title + " " + (p.summary ?? "")).lowercased()
            let score = names.reduce(0) { n, t in n + (theirs.contains(t) ? 2 : (text.contains(t) ? 1 : 0)) }
            return score > 0 ? (p, score) : nil
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.startedAt > $1.0.startedAt }.prefix(limit).map(\.0)
    }

    // MARK: Photos

    static func photos(_ m: Meeting) -> [MeetingPhoto] { m.laps.flatMap { $0.photos ?? [] } }

    // MARK: Topic thread

    struct Entry: Identifiable, Equatable {
        enum Kind: Equatable { case brief, photo }
        var id: String
        var at: Date
        var kind: Kind
        var title: String
        var text: String
        var photoID: UUID?
    }

    /// Everything on one topic, in time order: briefs that named it and photos tagged with it.
    static func thread(_ m: Meeting, topic: String) -> [Entry] {
        var out: [Entry] = []
        for (n, b) in briefs(m).enumerated() where (b.data.topics ?? []).contains(where: { sameTopic($0, topic) }) {
            out.append(Entry(id: "b\(n)", at: b.at, kind: .brief, title: b.label,
                             text: b.data.headline.isEmpty ? b.data.what : b.data.headline, photoID: nil))
        }
        for p in photos(m) where p.topic.map({ sameTopic($0, topic) }) ?? false {
            out.append(Entry(id: p.id.uuidString, at: p.takenAt, kind: .photo, title: p.label, text: p.about ?? "",
                             photoID: p.id))
        }
        return out.sorted { $0.at < $1.at }
    }
}
