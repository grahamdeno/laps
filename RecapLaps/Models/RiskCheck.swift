import Foundation

/// What something kept as a risk really is (0.25). A risk hasn't happened yet, might not, and would hurt a date, scope, cost or quality.
enum NotRisk: String, Codable, CaseIterable, Identifiable {
    case issue, question, dependency, action, worry
    var id: String { rawValue }
    var title: String {
        switch self {
        case .issue: return "Issue"
        case .question: return "Question"
        case .dependency: return "Dependency"
        case .action: return "Action"
        case .worry: return "Just a worry"
        }
    }
    var about: String {
        switch self {
        case .issue: return "It already happened. Make it an action"
        case .question: return "Something we need to find out"
        case .dependency: return "We're waiting on something"
        case .action: return "Someone just needs to do it"
        case .worry: return "Drop it, and don't raise it again"
        }
    }
    /// For the AI, so it doesn't log the same kind of thing again.
    var words: String {
        switch self {
        case .issue: return "an issue that already happened"
        case .question: return "a question"
        case .dependency: return "something they wait for"
        case .action: return "an action"
        case .worry: return "a general worry"
        }
    }
    var makesAction: Bool { self == .issue || self == .action }
    /// The past tense for Undo.
    var moved: String {
        switch self {
        case .issue, .action: return "Moved to actions"
        case .question: return "Moved to questions"
        case .dependency: return "Moved to milestones"
        case .worry: return "Dropped a worry"
        }
    }
}

/// What the AI suggests about one risk. Nothing changes until the user taps.
struct RiskAdvice: Equatable {
    /// Nil: it looks like a real risk.
    var kind: NotRisk?
    var why: String
    /// The action, question or thing waited for, in its own words.
    var text: String = ""
    /// A real risk an issue leaves behind.
    var leaves: String?
}

extension StatusBook {
    /// Takes a line off the risks and keeps what it became. The page remembers it, with everything heard, so a later meeting doesn't bring it back.
    /// An action is added to a meeting by the caller (`MeetingStore.notARisk`). `holds`: the milestone that waits for a dependency.
    static func notARisk(_ id: UUID, is kind: NotRisk, text: String, holds: UUID? = nil, leaves: String? = nil, in page: ProjectStatus, at now: Date = Date()) -> ProjectStatus {
        guard let it = page.items.first(where: { $0.id == id && $0.kind == .risk }) else { return page }
        var p = page
        p.items.removeAll { $0.id == id }
        p.proposals.removeAll { $0.itemID == id }
        p.movedAway.removeAll { $0.id == id }
        p.movedAway.append(.init(id: id, text: it.text, to: page.name, at: now, became: kind.rawValue, was: it))
        p.movedAway = Array(p.movedAway.suffix(100))

        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = clean.isEmpty ? it.text : clean
        func line(_ k: ProjectStatus.Kind, _ t: String) -> ProjectStatus.Item {
            ProjectStatus.Item(id: UUID(), kind: k, text: t, heardCount: max(it.heardCount, 1), confirmed: true, closed: false, sources: it.sources, updatedAt: now, area: it.area)
        }
        switch kind {
        case .question:
            let key = MeetingLibrary.key(words)
            if !p.gaps.contains(where: { MeetingLibrary.key($0) == key }) { p.gaps.append(words) }
            // Asked for again by the user, so an old "not needed" no longer counts. An answer stays.
            p.gapStates.removeAll { $0.key == key && $0.state != .answered }
            if let a = it.area { p.gapAreas[key] = a }
        case .dependency:
            let new = line(.milestone, words)
            p.items.append(new)
            if let holds, p.items.contains(where: { $0.id == holds && $0.kind == .milestone }) {
                p.needs.append(.init(from: WorkStep.ref(new.id), to: WorkStep.ref(holds), state: .yes, at: now))
            }
        case .issue, .action, .worry: break
        }
        if let leaves = leaves?.trimmingCharacters(in: .whitespacesAndNewlines), !leaves.isEmpty {
            var r = line(.risk, leaves)
            r.likelihood = it.likelihood
            r.impact = it.impact
            // The user just said it's one.
            r.riskSaid = true
            p.items.append(r)
        }
        return p
    }

    /// "The copy test failed" is an issue: for the AI, the newest from every page.
    static func notRiskExamples(_ pages: [ProjectStatus], most: Int = 12) -> [String] {
        var all: [(at: Date, words: String)] = []
        for m in pages.flatMap(\.movedAway) {
            guard let k = m.became.flatMap({ NotRisk(rawValue: $0) }) else { continue }
            all.append((m.at, "\u{201C}\(m.text)\u{201D} is \(k.words)"))
        }
        return all.sorted { $0.at > $1.at }.prefix(most).map(\.words)
    }
}
