import Foundation

/// What the user teaches Jonas (0.18), each change with its own Undo.
extension MeetingStore {
    private static let deviceKey = "learnedDevice"
    /// A name for this device's own counts; it says nothing about the device.
    static var deviceName: String {
        if let d = UserDefaults.standard.string(forKey: deviceKey) { return d }
        let d = String(UUID().uuidString.prefix(8))
        UserDefaults.standard.set(d, forKey: deviceKey)
        return d
    }

    // MARK: Thumbs

    /// Saves a thumb, or takes it off (`up` nil).
    func setThumb(_ up: Bool?, kind: String, target: String, text: String, project: String?, meetingID: UUID?, reasons: [String] = [], note: String? = nil, quiet: Bool = false) {
        let was = learned.thumb(kind, target)
        let n = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        changeLearned { b in
            b.thumbs.removeAll { $0.kind == kind && $0.target == target }
            if let up {
                b.thumbs.append(Thumb(id: was?.id ?? UUID(), up: up, kind: kind, target: target, reasons: reasons, note: (n ?? "").isEmpty ? nil : String((n ?? "").prefix(500)),
                                      text: String(text.prefix(900)), project: project, meetingID: meetingID))
            }
        }
        guard up == nil, !quiet, let was else { return }
        UndoCenter.shared.record("Took back a rating") { [weak self] in
            self?.changeLearned { b in if b.thumb(kind, target) == nil { b.thumbs.append(was) } }
        }
    }

    // MARK: Corrections

    /// The user put a line in their own words: when only a word or two changed, that's worth remembering.
    func learnWords(_ place: UUID, from: String, to: String, project: String?, meetingID: UUID?) {
        guard let c = PhraseChange.between(from, to) else { return }
        learn(Correction(kind: .words, place: place, from: c.from, to: c.to, project: project, meetingID: meetingID))
    }

    func learn(_ c: Correction) {
        changeLearned { b in
            b.corrections.removeAll { $0.id == c.id }
            b.corrections.append(c)
        }
    }

    /// Suggestions the user kept, and ones they turned down.
    func judged(kept: Int = 0, not: Int = 0) {
        guard kept + not > 0 else { return }
        if kept > 0 { TubeDrums.play(.right) }
        changeLearned { $0.count(kept: kept, not: not, device: Self.deviceName) }
    }

    var ruleIdeas: [RuleIdea] {
        guard !learned.corrections.isEmpty else { return [] }
        let actions = Dictionary(keptMeetings.flatMap { m in (m.actions ?? []).map { ($0.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let lines = Dictionary(projects.flatMap(\.items).map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        let have = Set(knowHow.notes.map { $0.text.lowercased() })
        return RuleIdea.find(learned, stands: { c in
            // Taken back since: it doesn't count. One no longer here still does.
            switch c.kind {
            case .maybe: return actions[c.place].map(\.isMaybe) ?? true
            case .words: return (actions[c.place]?.text ?? lines[c.place]).map { $0.lowercased().contains(c.to.lowercased()) } ?? true
            }
        }, source: { [weak self] c in
            c.meetingID.flatMap { self?.meeting($0) }.map { "\($0.title), \($0.startedAt.formatted(.dateTime.month(.abbreviated).day()))" } ?? c.project
        })
        .filter { !have.contains($0.rule.lowercased()) }
    }

    // MARK: Quick checks

    var everyCheck: [QuickCheck] { once("checks") { QuickCheck.find(projects, book: learned, rules: ruleIdeas) } }

    /// Up to three a day, on Today.
    var checksToday: [QuickCheck] { Array(everyCheck.prefix(max(0, QuickCheck.aDay - learned.answeredToday()))) }

    /// The user agreed to a rule: it becomes a standing note, on one project or everything.
    func keepRule(_ r: RuleIdea, project: String?) {
        UndoCenter.shared.together("Made it a rule") {
            guard saveNote(StandingNote(text: r.rule, scope: project == nil ? .everything : .project, about: project)) else { return }
            settle("rule:" + r.key, label: "Made it a rule")
            TubeDrums.play(.right)
        }
    }

    func dropRule(_ r: RuleIdea) { settle("rule:" + r.key, label: "Won't make it a rule") }

    func stillTrue(_ item: ProjectStatus.Item, in project: String) {
        editProject(project, label: "Still true") { p in
            guard let i = p.items.firstIndex(where: { $0.id == item.id }) else { return }
            p.items[i].stillTrueAt = Date()
        }
        countCheck("yes:" + item.id.uuidString)
    }

    /// Asked again in two weeks.
    func notSureYet(_ item: ProjectStatus.Item) { settle("true:" + item.id.uuidString, until: Date().addingTimeInterval(14 * 86_400), label: "Asking again in two weeks") }

    func itChanged(_ item: ProjectStatus.Item, to text: String, in project: String) {
        editLine(item.id, text: text, in: project)
        countCheck("yes:" + item.id.uuidString)
    }

    func answerReplaces(_ new: ProjectStatus.Item, _ old: ProjectStatus.Item, _ yes: Bool, in project: String) {
        editProject(project, label: yes ? "Replaced a decision" : "Kept both") { p in
            if yes { p = StatusBook.replace(old.id, with: new.id, in: p, at: Date()) }
            else if let i = p.items.firstIndex(where: { $0.id == new.id }) { p.items[i].mayReplace = nil }
        }
        countCheck("yes:" + new.id.uuidString)
    }

    /// Only counts toward today's three; Undo on the page itself brings the question back.
    private func countCheck(_ key: String) {
        TubeDrums.play(.right)
        changeLearned { $0.settle(key) }
    }

    /// "It's fine", or told: a place where the work doesn't match the order isn't raised again (0.35).
    func settleOrder(_ key: String, label: String) { settle(key, label: label) }

    /// Someone put aside from the user's teams counts again (0.43).
    func backOnTeams(_ name: String) {
        let key = Self.offTeamsKey(name)
        guard let was = learned.settled.first(where: { $0.key == key }) else { return }
        changeLearned { $0.settled.removeAll { $0.key == key } }
        UndoCenter.shared.record("\(name) back in the list") { [weak self] in self?.changeLearned { $0.settled.append(was) } }
    }

    private func settle(_ key: String, until: Date? = nil, label: String) {
        let was = learned.settled.first { $0.key == key }
        changeLearned { $0.settle(key, until: until) }
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeLearned { b in
                b.settled.removeAll { $0.key == key }
                if let was { b.settled.append(was) }
            }
        }
    }
}
