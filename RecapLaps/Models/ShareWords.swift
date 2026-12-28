import Foundation

/// What to say about a project to one kind of reader (0.31, from the approved picture). Written on the device from its page: no AI.
enum ShareWords {
    enum Reader: String, CaseIterable {
        case boss = "My boss", team = "My team", customer = "Customer", me = "Me"
        /// The same reader for slides.
        var audience: Deck.Audience { self == .team ? .team : self == .customer ? .customer : .leaders }
    }

    struct Part: Equatable, Identifiable {
        var lead = ""
        var text = ""
        /// Heard but not confirmed: the page's line, so a tap can settle it.
        var unsure: UUID?
        var id: String { lead + text }
        var plain: String { [lead, text].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    static func plain(_ parts: [Part]) -> String { parts.map(\.plain).joined(separator: "\n\n") }

    static func parts(_ page: ProjectStatus, for reader: Reader, actions: [(item: ActionItem, meeting: Meeting)] = [], signals: [String] = [], now: Date = Date(), calendar: Calendar = .current) -> [Part] {
        // Lines the user's position puts outside their plan never reach anyone (0.9.2).
        var p = page
        p.items.removeAll { $0.outOfPlan == true }
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }
        func list(_ l: [String]) -> String { l.map(tidy).joined(separator: "; ") + (l.isEmpty ? "" : ".") }
        let dates = MilestoneOrder.rows(p.open(.milestone), calendar: calendar).compactMap { r in r.due.map { (item: r.item, due: $0) } }
        let sure = dates.filter { $0.item.isFirm }, unsure = dates.filter { !$0.item.isFirm }
        let moved: [String] = sure.compactMap { r in
            guard let was = r.item.previousText.flatMap({ ActionDue.date(from: MilestoneOrder.dateWords($0), meetingDate: MilestoneOrder.firstHeard(r.item), calendar: calendar) }),
                  !calendar.isDate(was, inSameDayAs: r.due) else { return nil }
            return "\(ProjectLine.title(r.item.text)) moved from \(day(was)) to \(day(r.due))."
        }
        let asks = p.open(.ask).map(\.text)
        let maybe = unsure.prefix(3).map { Part(lead: "Not confirmed: \(lower(ProjectLine.title($0.item.text))) on \(day($0.due))", unsure: $0.item.id) }

        /// "Orion is at risk." and why, with what moved unless the why says it already.
        func stands() -> Part {
            let note = p.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let why = p.levelSetByUser == true || note.isEmpty ? StatusReport.say(p, signals: signals) : note
            let said = moved.filter { m in !why.lowercased().contains(m.split(separator: " ").first.map { $0.lowercased() } ?? "-") }
            let text = ([why.isEmpty || why.hasSuffix(".") ? why : why + "."] + said).filter { !$0.isEmpty }.joined(separator: " ")
            return Part(lead: p.level == .unknown ? "\(p.name)." : "\(p.name) is \(p.level.words.lowercased()).", text: text)
        }
        var out: [Part] = []
        switch reader {
        case .boss:
            out = [stands()]
            if !asks.isEmpty { out.append(Part(lead: "I need from you:", text: list(Array(asks.prefix(3))))) }
            out += maybe
        case .team:
            out = [stands()]
            let who = actions.prefix(5).map { a in "\(a.item.mine == true ? "Me" : a.item.owner.map { MeetingBrief.first($0) } ?? "Nobody yet"): \(lower(tidy(a.item.text)))" }
            if !who.isEmpty { out.append(Part(lead: "Who has what:", text: list(who))) }
            if !p.openGaps.isEmpty { out.append(Part(lead: "Still to find out:", text: p.openGaps.prefix(3).joined(separator: " "))) }
            out += maybe
        case .customer:
            // Dates they can count on, and nothing about risks, people or why.
            let next = sure.filter { $0.due >= calendar.startOfDay(for: now) }.prefix(4).map { "\(ProjectLine.title($0.item.text)), \(day($0.due))" }
            out.append(Part(lead: "\(p.name), what's next:", text: next.isEmpty ? "dates to follow." : list(next)))
            if !moved.isEmpty { out.append(Part(text: moved.joined(separator: " "))) }
        case .me:
            for s in StatusReport.sections(p, format: .weekly, now: now, signals: signals) { out.append(Part(lead: "\(s.title.prefix(1))\(s.title.dropFirst().lowercased()):", text: s.lines.joined(separator: " "))) }
            if !p.openGaps.isEmpty { out.append(Part(lead: "Not known yet:", text: p.openGaps.joined(separator: " "))) }
            out += maybe
        }
        return out
    }

    private static func tidy(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " .;\n")) }
    /// A line that starts a sentence goes on inside one; a name or "PI" keeps its capitals.
    private static func lower(_ s: String) -> String {
        guard let f = s.first, let w = s.split(separator: " ").first, w.dropFirst().allSatisfy({ $0.isLowercase }), Self.verbs.contains(w.lowercased()) || w.count > 3 && w.hasSuffix("ing") else { return s }
        return f.lowercased() + s.dropFirst()
    }
    private static let verbs: Set<String> = ["train", "send", "write", "book", "ask", "check", "rerun", "run", "test", "move", "finish", "start", "review", "update", "set", "get", "give", "make", "find", "fix", "build", "plan", "schedule", "draft", "share"]
}
