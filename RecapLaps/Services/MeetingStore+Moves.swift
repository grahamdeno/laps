import Foundation

// The next move for each kind of page (0.84, drawings 113 to 124). Put together on the device from what's kept. A button either changes the app, with Undo, puts a question on a meeting, or opens words that are ready: nothing is sent.

/// What a page asks for with a sheet of its own.
enum MovePick: Identifiable, Equatable {
    case who(ThingRef), date(ThingRef), answer(ThingRef), heard(ThingRef), someone(question: String, project: String)
    var id: String {
        switch self {
        case .who(let r): return "who" + r.name
        case .date(let r): return "date" + r.name
        case .answer(let r): return "answer" + r.name
        case .heard(let r): return "heard" + r.name
        case .someone(let q, let p): return "someone" + q + p
        }
    }
}

extension MeetingStore {
    // MARK: Who and when

    /// The next meeting with someone, in the coming week. Names from the calendar stay on the device.
    func nextWith(_ name: String, now: Date = Date()) -> UpcomingMeeting? {
        guard !isMe(name) else { return nil }
        let week = once("nextWeek") { () -> [UpcomingMeeting] in
            let today = CalendarReminders.shared.todaysMeetings().filter { $0.start > now }
            let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
            return today + CalendarReminders.shared.meetings(from: end, to: end.addingTimeInterval(6 * 86_400))
        }
        // A meeting with a crowd isn't where one person is asked.
        return week.filter { $0.attendees.count <= 15 && MeetingBrief.isHere(name, $0.attendees) }.min { $0.start < $1.start }
    }

    /// Puts a question on a meeting's brief, with Undo.
    func askThere(_ question: String, _ m: UpcomingMeeting) {
        let id = MeetingBrief.id(m.title, m.start), had = AskAt.questions(id).contains(question)
        AskAt.set(question, id, true)
        objectWillChange.send()
        if !had { UndoCenter.shared.record("To ask in \(m.title)") { [weak self] in AskAt.set(question, id, false); self?.objectWillChange.send() } }
        Platform.announce("It\u{2019}s on your list for \(m.title)")
    }

    private func write(_ t: Tell) { UndoCenter.shared.telling = t }

    /// Ask them when they meet, else the message, ready to open. `question`: how it reads on the meeting's list.
    private func reach(_ who: String, _ t: Tell, question: String, now: Date, into m: inout PageMove) {
        let first = FrontLines.short(who)
        if let n = nextWith(who, now: now) {
            let on = AskAt.questions(MeetingBrief.id(n.title, n.start)).contains(question)
            if on {
                m.stand += (m.stand.isEmpty ? "" : " ") + "It\u{2019}s on your list for \(n.title), \(MoveWords.when(n.start, now: now))."
                m.small.insert(.init("Write to \(first) now") { [weak self] in self?.write(t) }, at: 0)
            } else {
                m.stand += (m.stand.isEmpty ? "" : " ") + "You see \(first) \(MoveWords.when(n.start, now: now))."
                m.main = .init(MoveWords.askButton(first, n.start, now: now)) { [weak self] in self?.askThere(question, n) }
                m.small.insert(.init("Write to \(first) now") { [weak self] in self?.write(t) }, at: 0)
            }
        } else {
            m.draft = t.words
            m.main = .init("Open message to \(first)") { [weak self] in self?.write(t) }
        }
    }

    /// The exact line from the meeting, when the transcript has it.
    private func heard(_ words: String?, in id: UUID, pick: (() -> Void)?) -> PageMove.Said? {
        guard let words, !words.isEmpty, let m = meeting(id), let l = HeardContext.window(m, heard: words, before: 0, after: 0).lines.first(where: \.isHeard) else { return nil }
        let t = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 8 else { return nil }
        return .init(words: String(t.prefix(240)) + (t.count > 240 ? "\u{2026}" : ""), by: [l.speakers.count == 1 ? l.speakers[0] : nil, m.title, ThingStory.day(m.startedAt)].compactMap { $0 }.joined(separator: ", "), open: pick)
    }

    private func lines(_ refs: [ThingRef], now: Date) -> [PageMove.Line] {
        refs.compactMap { r in
            guard let n = thingName(r) else { return nil }
            let due = dueDay(r), late = isOpen(r) && FrontLines.daysLate(due, now: now) > 0
            let who = n.owner.map { isMe($0) ? "You" : MeetingBrief.first($0) }
            let detail = [who, due == nil ? nil : FrontLines.due(due, now: now)].compactMap { $0 }.joined(separator: ", ")
            return PageMove.Line(n.title, detail, warn: late, id: r.name, open: { AskAnywhere.shared.go = r.isJira ? .jiraItem(r.id) : .thing(r.kind, r.id) })
        }
    }

    /// An action's due day, or a line's date.
    func dueDay(_ r: ThingRef) -> Date? {
        if let a = action(r) { return ActionDue.date(from: a.action.due, meetingDate: a.meeting.startedAt) }
        if r.isJira { return jira.item(r.id)?.targetEnd }
        return knownDate(r)?.day
    }

    private func edit(_ r: ThingRef, _ label: String, _ change: @escaping (inout ProjectStatus.Item) -> Void) {
        guard let l = line(r) else { return }
        editProject(l.project.name, label: UndoWords.named(label, ProjectLine.title(l.item.text))) { p in
            guard let i = p.items.firstIndex(where: { $0.id == l.item.id }) else { return }
            change(&p.items[i]); p.items[i].updatedAt = Date()
        }
    }

    // MARK: Pages

    /// The top of one thing's page. Nil: it isn't kept any more.
    func move(for r: ThingRef, now: Date = Date(), pick: @escaping (MovePick) -> Void) -> PageMove? {
        if let a = action(r) { return actionMove(r, a.action, a.meeting, now, pick) }
        if let q = question(r) { return questionMove(r, q.text, q.project, now, pick) }
        guard let l = line(r) else { return nil }
        switch l.item.kind {
        case .milestone: return dateMove(r, l.item, l.project, now, pick)
        case .risk: return riskMove(r, l.item, l.project, now, pick)
        case .decision: return decisionMove(r, l.item, l.project, now, pick)
        case .ask: return needMove(r, l.item, l.project, now, pick)
        }
    }

    private func actionMove(_ r: ThingRef, _ a: ActionItem, _ m: Meeting, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove(head: a.text)
        let due = ActionDue.date(from: a.due, meetingDate: m.startedAt), when = due == nil ? "It has no date." : FrontLines.due(due, now: now) + "."
        let holds = MoveWords.holds(waiting(for: r).compactMap { thingName($0)?.title }), project = a.projects(in: m).first ?? m.title
        p.said = heard(a.originalText ?? a.text, in: m.id, pick: { pick(.heard(r)) })
        let done = PageMove.Act("It\u{2019}s done") { [weak self] in TubeDrums.play(.done); self?.setAction(meetingID: m.id, actionID: a.id, done: true) }
        if a.done { p.stand = "Done."; p.small = [.init("Not done") { [weak self] in self?.setAction(meetingID: m.id, actionID: a.id, done: false) }]; return p }
        if a.isDismissed { p.stand = "You said this isn\u{2019}t an action."; return p }
        func stand(_ s: String) -> String { [s, holds].filter { !$0.isEmpty }.joined(separator: " ") }
        if a.mine == true {
            p.stand = stand("This is yours. \(when)")
            // "Ask Marcus whether…" is done by asking him.
            if let who = everyone.first(where: { isKnown($0) && Tell.asking(a.text, who: $0, project: project, due: due, now: now) != nil }), let t = Tell.asking(a.text, who: who, project: project, due: due, now: now) {
                reach(who, t, question: a.text, now: now, into: &p)
                p.small += [done]
            } else {
                p.main = done
                p.small = [.init("Help me with it") { AskAnywhere.shared.go = .sheet(a.id) }]
            }
        } else if Self.isNobodys(a) {
            p.stand = stand("Nobody has this. \(when)")
            p.ask = "Can you do this yourself, or does it need someone?"
            p.answers = [.init("I\u{2019}ll do it") { [weak self] in self?.updateAction(meetingID: m.id, actionID: a.id, label: "Marked as mine") { $0.mine = true } }]
            if let who = wouldTake(a, in: m) { p.answers.append(.init("Give it to \(MeetingBrief.first(who))") { [weak self] in self?.give(a, meetingID: m.id, to: who) }) }
            p.answers += [.init("Pick someone") { pick(.who(r)) }]
            p.small = [done]
        } else {
            let who = a.owner ?? "", first = FrontLines.short(who), quiet = MoveWords.isQuiet(m.startedAt, now: now) && FrontLines.daysLate(due, now: now) > 0
            p.stand = stand("\(who) \(Tell.several(who) ? "have" : "has") it. \(when)" + (quiet ? " Last heard \(MoveWords.ago(m.startedAt, now: now))." : ""))
            if isKnown(who) { reach(who, .status(a.text, who: who, project: project, due: due, now: now), question: "Where are we on \(Tell.about(a.text))?", now: now, into: &p) }
            p.small += [.init("\(first) answered") { [weak self] in guard let self else { return }; AskAnywhere.shared.start(self, about: AskAbout.thing(r, self)) }, done]
        }
        return p
    }

    private func riskMove(_ r: ThingRef, _ i: ProjectStatus.Item, _ page: ProjectStatus, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove(head: i.text)
        let hits = waiting(for: r), titles = hits.compactMap { thingName($0)?.title }
        let last = ([i.updatedAt, i.stillTrueAt].compactMap { $0 } + i.sources.map(\.date)).max() ?? i.updatedAt
        let would = titles.isEmpty ? "Nobody has said what this would delay." : "If it happens, it delays \(MoveWords.list(titles.prefix(2).map(Tell.the)))."
        p.said = i.sources.last.flatMap { s in heard(s.heard ?? i.text, in: s.meetingID, pick: { pick(.heard(r)) }) }
        let size = [i.likelihood.map { ["Unlikely", "Possible", "Likely"][max(0, min(2, $0 - 1))] }, i.impact.map { ["small effect", "medium effect", "big effect"][max(0, min(2, $0 - 1))] }].compactMap { $0 }.joined(separator: ", ")
        p.after = [.init(title: "How big", lines: size.isEmpty && i.column == .notRoamed ? [] : [.init(size.isEmpty ? i.column.plain : size, size.isEmpty ? "" : i.column.plain)])]
        if i.closed {
            p.standing = .init(words: "Not a risk any more", level: .fine)
            p.small = [.init("It\u{2019}s back") { [weak self] in self?.close(r, false) }]
            return p
        }
        let happened = PageMove.Act("It happened") { [weak self] in self?.edit(r, "It happened") { $0.happenedAt = now; $0.confirmed = true } }
        let gone = PageMove.Act("It\u{2019}s gone") { [weak self] in self?.close(r, true) }
        if let at = i.happenedAt {
            p.standing = .init(words: "It happened, \(ThingStory.day(at))", level: .warn)
            p.stand = titles.isEmpty ? "Nobody has said what it delays." : "What waits on it may have to move."
            p.parts = [.init(title: "What it hits", lines: lines(hits, now: now))]
            let owners = Array(Set(hits.compactMap { thingName($0)?.owner }.filter { isKnown($0) })).sorted()
            if let who = owners.first {
                let t = Tell(who: who, project: page.name, words: "\(MeetingBrief.greet(who)), this happened on \(page.name): \(MeetingBrief.ended(Tell.lower(i.text))) What does it do to your dates?", subject: "\(page.name): \(ProjectLine.title(i.text))")
                reach(who, t, question: "What does this do to your dates: \(Tell.lower(i.text))?", now: now, into: &p)
            }
            p.small += [.init("It\u{2019}s dealt with") { [weak self] in self?.close(r, true) }, .init("It didn\u{2019}t happen") { [weak self] in self?.edit(r, "It didn\u{2019}t happen") { $0.happenedAt = nil } }]
            return p
        }
        if let who = i.holder, !who.isEmpty {
            p.stand = "\(would) \(isMe(who) ? "You have it" : "\(who) has it")."
            if MoveWords.isQuiet(last, now: now) {
                p.stand += " Nobody has said anything since \(ThingStory.day(last))."
                p.ask = "Is this still a risk?"
                p.answers = [.init("Yes, still") { [weak self] in self?.edit(r, "Still a risk") { $0.stillTrueAt = now } }, .init("No, it\u{2019}s gone", gone.go), happened]
                if isKnown(who) { p.answers.append(.init("Ask \(MeetingBrief.first(who))") { [weak self] in self?.write(.status(i.text, who: who, project: page.name, due: nil)) }) }
            } else if isKnown(who) {
                let t = Tell(who: who, project: page.name, words: "\(MeetingBrief.greet(who)), what\u{2019}s the next step on this risk? \(MeetingBrief.ended(i.text))", subject: "\(page.name): \(ProjectLine.title(i.text))")
                reach(who, t, question: "What\u{2019}s the next step on this risk: \(Tell.lower(i.text))?", now: now, into: &p)
                p.small += [happened, gone]
            } else { p.small = [happened, gone, .init("Give it to someone") { pick(.who(r)) }] }
        } else {
            p.stand = would + " Nobody has it."
            if let l = likelyOwners(i, in: page.name).first(where: { !isMe($0.name) }) {
                p.parts = [.init(title: "I\u{2019}d give it to", lines: [.init(l.name, l.why)])]
                p.main = .init("Give it to \(MeetingBrief.first(l.name))") { [weak self] in self?.setRiskOwner(i.id, l.name, in: page.name) }
                p.small = [.init("Someone else") { pick(.who(r)) }, happened, gone]
            } else { p.main = .init("Pick someone") { pick(.who(r)) }; p.small = [happened, gone] }
        }
        return p
    }

    private func dateMove(_ r: ThingRef, _ i: ProjectStatus.Item, _ page: ProjectStatus, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove()
        let d = knownDate(r), title = ProjectLine.title(i.text), cal = Calendar.current
        let after = waiting(for: r).filter { isOpen($0) }
        p.said = i.sources.last.flatMap { s in heard(s.heard ?? i.text, in: s.meetingID, pick: { pick(.heard(r)) }) }
        p.after = [.init(title: "What moves if it moves", lines: lines(after, now: now))]
        let owner = i.holder.flatMap { isKnown($0) ? $0 : nil }, move = PageMove.Act("Move it") { pick(.date(r)) }
        guard let day = d?.day else {
            p.head = title
            p.stand = "Nobody has given a day for this." + (i.holder.map { " \($0) has it." } ?? "")
            if let who = owner { reach(who, Tell(who: who, project: page.name, words: "\(MeetingBrief.greet(who)), what day do you expect to finish \(Tell.the(title))?", subject: "A day for \(title)"), question: "What day for \(Tell.the(title))?", now: now, into: &p); p.small.append(.init("Set the date") { pick(.date(r)) }) } else { p.main = .init("Set the date") { pick(.date(r)) } }
            return p
        }
        p.head = (d?.how == .workedOut ? "About " : "") + ThingStory.day(day)
        if i.closed {
            p.standing = .init(words: "It happened", level: .fine); p.stand = "\(title) is done."
            p.small = [.init("It isn\u{2019}t done") { [weak self] in self?.close(r, false) }]
            return p
        }
        let away = MoveWords.away(day, now: now), who = i.holder.map { isMe($0) ? " You have it." : " \($0) has it." } ?? " Nobody has it."
        if cal.startOfDay(for: day) < cal.startOfDay(for: now) {
            p.standing = .init(words: "The day has passed", level: .warn)
            p.stand = "\(away).\(who)"
            p.ask = "Did this happen?"
            p.answers = [.init("Yes") { [weak self] in self?.close(r, true) }, .init("Not yet, move it", move.go)]
            if let who = owner { p.answers.append(.init("Ask \(MeetingBrief.first(who))") { [weak self] in self?.write(.status(title, who: who, project: page.name, due: day)) }) }
            return p
        }
        // Jira and a meeting say different days: both, and no push either way.
        if let k = i.jiraKey, !k.isEmpty, i.reportUses == nil, let j = jira.item(k), let there = j.targetEnd, abs(there.timeIntervalSince(day)) > 2.5 * 86_400, d?.how != .jira {
            p.standing = .init(words: "Two different days", level: .warn)
            p.stand = "You have \(ThingStory.day(day)). Jira says \(ThingStory.day(there)), on \(k).\(who)"
            p.ask = "Which one is right?"
            p.answers = [.init(ThingStory.day(day)) { [weak self] in self?.edit(r, "Kept \(ThingStory.day(day))") { $0.reportUses = "meeting" } }, .init(ThingStory.day(there)) { [weak self] in self?.moveLine(r, to: there) }]
            if let who = owner { p.answers.append(.init("Ask \(MeetingBrief.first(who))") { [weak self] in self?.write(Tell(who: who, project: page.name, words: "\(MeetingBrief.greet(who)), is \(Tell.the(title)) \(ThingStory.day(day)) or \(ThingStory.day(there))?", subject: "\(page.name): \(title)")) }) }
            return p
        }
        let before = waitsOn(r).filter { isOpen($0) }, late = before.filter { FrontLines.daysLate(dueDay($0), now: now) > 0 || (dueDay($0) ?? .distantPast) > day }
        let serious = page.open(.risk).filter { k in k.outOfPlan != true && (k.likelihood ?? 0) >= 3 && (k.impact ?? 0) >= 2 && (waiting(for: .line(k.id)).contains(r) || Subject.names(title, in: k.text)) }
        let newest = (i.sources.map(\.date) + before.compactMap { action($0)?.meeting.startedAt } + serious.map(\.updatedAt)).max() ?? i.updatedAt
        let hold = MoveWords.hold(late: late.compactMap { thingName($0)?.title }, open: before.compactMap { thingName($0)?.title }, risks: serious.map(\.text), yourWord: i.holdsAt, newest: newest, anything: !waitsOn(r).isEmpty)
        let holds = PageMove.Act("It will hold") { [weak self] in self?.edit(r, "It will hold") { $0.holdsAt = Date() } }
        switch hold {
        case .trouble(let why):
            p.standing = .init(words: "It may not hold", level: .warn)
            p.stand = "\(away).\(who)"
            p.parts = [.init(title: "In the way", lines: lines(late, now: now) + serious.map { k in .init(k.text, k.holder.map { "\($0) has it" } ?? "A risk nobody has", warn: k.holder == nil, id: k.id.uuidString, open: { AskAnywhere.shared.go = .thing("line", k.id.uuidString) }) })]
            _ = why
            if let first = late.first, let n = thingName(first), let w = n.owner, isKnown(w) {
                reach(w, Tell(who: w, project: page.name, words: "\(MeetingBrief.greet(w)), \(Tell.the(title)) on \(ThingStory.day(day)) waits on \(Tell.the(Tell.thing(n.title))). What date can you make?", subject: "\(page.name): \(title)"), question: "What date can you make for \(Tell.the(Tell.thing(n.title)))?", now: now, into: &p)
            }
            p.small += [move, holds]
        case .fine:
            p.standing = .init(words: "It should hold", level: .fine)
            p.stand = "\(away).\(who) Nothing for you to do here."
            p.small = [move]
        case .yourWord(let at):
            p.standing = .init(words: "It will hold, you said \(ThingStory.day(at))", level: .fine)
            p.stand = "\(away).\(who) I\u{2019}ll speak up if something changes."
            p.small = [move]
        case .cantTell:
            p.standing = .init(words: "I can\u{2019}t tell if it holds", level: .unknown)
            p.stand = "\(away).\(who)"
            p.parts = [.init(title: "It waits on", lines: lines(before, now: now))]
            if let who = owner { reach(who, Tell(who: who, project: page.name, words: "\(MeetingBrief.greet(who)), does \(ThingStory.day(day)) still hold for \(Tell.the(title))?", subject: "\(page.name): \(title)"), question: "Does \(ThingStory.day(day)) still hold for \(Tell.the(title))?", now: now, into: &p) }
            p.small += [move, holds]
        }
        return p
    }

    private func questionMove(_ r: ThingRef, _ text: String, _ page: ProjectStatus, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove(head: text)
        let key = MeetingLibrary.key(text), state = page.gapState(text)
        if state?.state == .answered {
            p.standing = .init(words: "Answered", level: .fine); p.stand = state?.answer ?? ""
            p.small = [.init("Change the answer") { pick(.answer(r)) }, .init("It\u{2019}s still open") { [weak self] in self?.setGap(text, nil, in: page.name) }]
            return p
        }
        if state?.state == .notNeeded { p.stand = "You said it doesn\u{2019}t matter."; p.small = [.init("It does") { [weak self] in self?.setGap(text, nil, in: page.name) }]; return p }
        let why = page.gapWhys[key] ?? "", area = knowHow.area(for: text, tagged: page.gapAreas[key]), stuck = waiting(for: r)
        let who = area.map { whoCanAnswer(text, in: $0, on: [page.name]) }?.first { isKnown($0.name) }
        p.stand = [state?.state == .asked ? "You asked \(MoveWords.ago(state!.at, now: now)), and nobody has answered." : nil, why.isEmpty ? nil : MeetingBrief.ended(why)].compactMap { $0 }.joined(separator: " ")
        p.parts = [.init(title: "Waiting for the answer", lines: lines(stuck, now: now))]
        let know = PageMove.Act("I know the answer") { pick(.answer(r)) }, not = PageMove.Act("It doesn\u{2019}t matter") { [weak self] in self?.setGap(text, .notNeeded, in: page.name) }
        if let who {
            p.parts.insert(.init(title: "Who would know", lines: [.init(who.name, who.why)]), at: 0)
            var t = Tell.question(text, who: who.name, project: page.name)
            t.done = { [weak self] in self?.setGap(text, .asked, in: page.name) }
            reach(who.name, t, question: text, now: now, into: &p)
            p.small += [know, not]
        } else {
            p.ask = "I don\u{2019}t know who would know. Do you?"
            p.answers = [.init("Pick someone") { pick(.someone(question: text, project: page.name)) }, know, not]
        }
        return p
    }

    private func decisionMove(_ r: ThingRef, _ i: ProjectStatus.Item, _ page: ProjectStatus, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove(head: i.text)
        let s = i.sources.last, m = s.flatMap { meeting($0.meetingID) }, at = s?.date ?? i.updatedAt
        let note = m.flatMap { m in (m.record?.decisions ?? []).first { GapMatch.similar($0, i.text) }.flatMap { m.note(of: $0) } }
        p.said = s.flatMap { s in heard(s.heard ?? i.text, in: s.meetingID, pick: { pick(.heard(r)) }) }
        if i.closed {
            p.standing = .init(words: "No longer true", level: .unknown); p.stand = "Decided \(ThingStory.day(at))."
            p.small = [.init("It still stands") { [weak self] in self?.close(r, false) }]
            return p
        }
        if let old = i.mayReplace.flatMap({ o in page.items.first { $0.id == o } }) {
            p.standing = .init(words: "Two decisions don\u{2019}t fit together", level: .warn)
            p.parts = [.init(title: "Before", lines: [.init(old.text, old.sources.last.map { ThingStory.day($0.date) } ?? "", id: old.id.uuidString)]), .init(title: "Then", lines: [.init(i.text, ThingStory.day(at), id: i.id.uuidString)])]
            p.ask = "Which one stands?"
            func settle(_ label: String, closing: UUID?) { editProject(page.name, label: label) { q in if let c = closing, let k = q.items.firstIndex(where: { $0.id == c }) { q.items[k].closed = true; q.items[k].updatedAt = Date() }; if let k = q.items.firstIndex(where: { $0.id == i.id }) { q.items[k].mayReplace = nil } } }
            p.answers = [.init("The first one") { settle("The older one stands", closing: i.id) }, .init("The new one") { settle("The new one stands", closing: old.id) }, .init("Both") { settle("Both stand", closing: nil) }]
            return p
        }
        let who = note?.who.flatMap { $0.isEmpty ? nil : $0 }
        p.standing = .init(words: "It stands", level: .fine)
        p.stand = "Decided \(ThingStory.day(at))\(who.map { " by \($0)" } ?? "")." + " " + (note?.why.flatMap { $0.isEmpty ? nil : MeetingBrief.ended($0) } ?? "Nobody said why.")
        // Whoever has work that goes with it, wasn't there, and hasn't been told.
        let know = Set((i.knows ?? []).map(KnowHow.plain)), there = m?.attendees ?? [], words = GapMatch.words(i.text)
        var seen = Set<String>(), tell: [(name: String, doing: String)] = []
        for a in rankedActions(for: page.name) {
            guard let o = a.item.owner, isKnown(o), !know.contains(KnowHow.plain(o)), !MeetingBrief.isHere(o, there), a.meeting.startedAt <= at,
                  threads.together(with: r).contains(.action(a.item.id)) || GapMatch.words(a.item.text).intersection(words).count >= 2, seen.insert(KnowHow.plain(o)).inserted else { continue }
            tell.append((o, a.item.text))
        }
        if let f = tell.first {
            p.parts = [.init(title: tell.count == 1 ? "Hasn\u{2019}t heard" : "Haven\u{2019}t heard", lines: tell.prefix(4).map { t in .init(t.name, "Working on: \(Tell.lower(t.doing))") })]
            func knows(_ n: [String], _ label: String) { edit(r, label) { $0.knows = ($0.knows ?? []) + n } }
            var t = Tell(who: f.name, project: page.name, words: "\(MeetingBrief.greet(f.name)), this was decided on \(ThingStory.day(at)): \(MeetingBrief.ended(Tell.lower(i.text))) Does it change what you\u{2019}re doing?", subject: "\(page.name): \(ProjectLine.title(i.text))")
            t.done = { knows([f.name], "\(MeetingBrief.first(f.name)) knows") }
            p.draft = t.words
            p.main = .init("Open message to \(MeetingBrief.first(f.name))") { [weak self] in self?.write(t) }
            p.small = [.init(tell.count == 1 ? "\(MeetingBrief.first(f.name)) knows" : "They know") { knows(tell.map(\.name), "They know") }]
        } else { p.stand += " Nothing for you to do here." }
        p.small.append(.init("It\u{2019}s no longer true") { [weak self] in self?.close(r, true) })
        return p
    }

    /// Something needed from someone.
    private func needMove(_ r: ThingRef, _ i: ProjectStatus.Item, _ page: ProjectStatus, _ now: Date, _ pick: @escaping (MovePick) -> Void) -> PageMove {
        var p = PageMove(head: i.text)
        p.said = i.sources.last.flatMap { s in heard(s.heard ?? i.text, in: s.meetingID, pick: { pick(.heard(r)) }) }
        if i.closed { p.standing = .init(words: "Settled", level: .fine); p.small = [.init("It\u{2019}s still needed") { [weak self] in self?.close(r, false) }]; return p }
        let since = i.sources.map(\.date).min() ?? i.updatedAt, done = PageMove.Act("It came in") { [weak self] in self?.close(r, true) }
        p.stand = ["Open since \(ThingStory.day(since)).", MoveWords.holds(waiting(for: r).compactMap { thingName($0)?.title })].filter { !$0.isEmpty }.joined(separator: " ")
        if let who = i.holder, isKnown(who) { reach(who, .status(i.text, who: who, project: page.name, due: nil, now: now), question: i.text, now: now, into: &p); p.small.append(done) }
        else { p.ask = "Who is this needed from?"; p.answers = [.init("Pick someone") { pick(.who(r)) }, done] }
        return p
    }
}
